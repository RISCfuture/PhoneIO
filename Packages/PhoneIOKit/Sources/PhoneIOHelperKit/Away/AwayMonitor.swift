public import Foundation
import OSLog
public import PhoneIOCore

/// Watches the waiting sessions and the person's presence, and rings the phone when a session
/// needs them and they are away, or notifies it when ringing is not called for.
public actor AwayMonitor {
  private static let log = Logger(subsystem: "codes.tim.PhoneIO", category: "away")

  /// How long after saying they are leaving the person may still be at the Mac wrapping up.
  private static let leavingGrace: Duration = .seconds(60)

  /// How recent input must be to show the person is at the Mac.
  private static let atMac: Duration = .seconds(AwayPolicy.atMacSeconds)

  /// How long after its turn ended a waiting session still keeps a Mac on battery awake.
  private static let batteryWakeLimit: Duration = .seconds(60 * 60)

  private let sessions: any SessionAnswering
  private let calls: any PhoneRinging
  private let presence: any PresenceSensing
  private let classifier: any TurnClassifying
  private let localClassifier = ClosingWordsClassifier()
  private let notifier: any PhoneNotifying
  private let wake: any WakeHolding
  private let settings: SettingsStore
  private let tick: Duration

  private var stages: [TurnKey: Stage] = [:]

  /// The turns the classifier has judged. The others stand as their closing words alone say.
  private var judged: Set<TurnKey> = []
  private var outlooks: [SessionKey: RingOutlook] = [:]

  /// The outlook of each turn whose ring was held, from when the phone was first told why.
  private var holdOutlooks: [TurnKey: RingOutlook] = [:]

  /// The turns rung about a second time because their first call was cut off.
  private var calledBack: Set<TurnKey> = []
  private let leaving = Broadcast(false)
  private var leftAt: Date? {
    didSet { leaving.send(isLeaving) }
  }
  private var watchers: [UUID: AsyncStream<Warning?>.Continuation] = [:]

  /// The ring the Mac is warning about, if any.
  public private(set) var warning: Warning? {
    didSet { if warning != oldValue { watchers.values.forEach { $0.yield(warning) } } }
  }

  /// Whether the person said they were leaving the Mac.
  public var isLeaving: Bool { leftAt != nil }

  /// Creates a monitor that watches the registry's sessions, rings through the coordinator and
  /// notifies through the notifier.
  ///
  /// The classifier is asked about a turn only once a ring or a notification could follow.
  public init(
    registry: SessionRegistry,
    calls: CallCoordinator,
    presence: any PresenceSensing,
    classifier: any TurnClassifying,
    notifier: any PhoneNotifying,
    settings: SettingsStore
  ) {
    self.init(
      sessions: registry,
      calls: calls,
      presence: presence,
      classifier: classifier,
      notifier: notifier,
      wake: SystemWake(),
      settings: settings,
      tick: .seconds(2)
    )
  }

  init(
    sessions: any SessionAnswering,
    calls: any PhoneRinging,
    presence: any PresenceSensing,
    classifier: any TurnClassifying,
    notifier: any PhoneNotifying,
    wake: any WakeHolding,
    settings: SettingsStore,
    tick: Duration
  ) {
    self.sessions = sessions
    self.calls = calls
    self.presence = presence
    self.classifier = classifier
    self.notifier = notifier
    self.wake = wake
    self.settings = settings
    self.tick = tick
  }

  /// Keeps watch until the task is cancelled.
  public func run() async {
    while !Task.isCancelled {
      await evaluate(at: .now)
      try? await Task.sleep(for: tick)
    }
    await wake.allowSleep()
  }

  /// Notes that the person is leaving the Mac, or is back.
  public func setLeaving(_ isLeaving: Bool, at now: Date = .now) {
    leftAt = isLeaving ? now : nil
  }

  /// Whether the person said they were leaving the Mac, now and each time that changes.
  nonisolated public func departures() -> AsyncStream<Bool> {
    leaving.updates()
  }

  /// Calls off the ring the Mac is warning about: the person says they are here.
  public func callOffWarning() {
    leftAt = nil
    if let warnedTurn { standDown(warnedTurn) }
  }

  /// Rings at once for the session the Mac is warning about, since the person asked for the call.
  ///
  /// - Throws: Why the phone could not be rung.
  public func ringWithoutWaiting() async throws {
    guard let warnedTurn else { return }
    warning = nil
    try await ring(for: warnedTurn, isRequested: true)
  }

  /// The warnings as they start and end, beginning with the current one.
  public func warnings() -> AsyncStream<Warning?> {
    let id = UUID()
    let (stream, continuation) = AsyncStream.makeStream(
      of: Warning?.self,
      bufferingPolicy: .bufferingNewest(1)
    )
    watchers[id] = continuation
    continuation.onTermination = { [weak self] _ in Task { await self?.forget(id) } }
    continuation.yield(warning)
    return stream
  }

  /// What the monitor sees now, and what it makes of each waiting session.
  public func status() async -> AwayStatus {
    AwayStatus(presence: await presence.presence(), isLeaving: isLeaving, outlooks: outlooks)
  }

  /// Looks at the sessions and the person once, and warns, rings, notifies or calls a ring off
  /// as due.
  func evaluate(at now: Date) async {
    let settings = await settings.settings
    let presence = await presence.presence()
    noteReturn(presence, at: now)
    let waiting = await sessions.summaries.filter {
      $0.status == .waiting && settings.allows(folder: $0.workingDirectory)
    }
    forgetTurns(notIn: waiting)
    await callOffRing(unlessNeededBy: waiting, presence: presence)
    for session in waiting.sorted(by: {
      ($0.finishedTurn?.endedAt ?? now) < ($1.finishedTurn?.endedAt ?? now)
    }) {
      await consider(session, presence: presence, settings: settings, at: now)
    }
    await holdWake(for: waiting, canRingPhone: settings.canRingPhone, at: now)
  }

  private func forget(_ id: UUID) {
    watchers[id] = nil
  }

  /// A ring the Mac is warning about, so the person can call it off by touching the Mac.
  public struct Warning: Sendable, Equatable {
    public let session: SessionKey
    public let ringsAt: Date
  }
}

// MARK: - One session's turn

extension AwayMonitor {
  private static func hour(of date: Date) -> Int {
    Calendar.current.component(.hour, from: date)
  }

  private static func key(of session: SessionSummary) -> TurnKey? {
    session.finishedTurn.map { TurnKey(session: session.key, turn: $0.id) }
  }

  private func consider(
    _ session: SessionSummary,
    presence: Presence,
    settings: HelperSettings,
    at now: Date
  ) async {
    guard let turn = session.finishedTurn, let key = Self.key(of: session) else { return }
    let policy = settings.away
    let verdict = policy.verdict(
      waited: .seconds(now.timeIntervalSince(turn.endedAt)),
      presence: presence,
      isLeaving: isLeaving,
      hour: Self.hour(of: now)
    )
    await judgeIfItMatters(turn, as: key, of: session, verdict: verdict, settings: settings)
    switch stages[key] {
      case nil:
        stages[key] = await stage(after: turn, of: session, judgedBy: localClassifier)
        await consider(session, presence: presence, settings: settings, at: now)
      case .asking:
        await act(on: verdict, for: key, of: session, policy: policy, at: now)
      case .finished:
        outlooks[session.key] = .nothingAsked
        guard policy.notifiesOfFinishedWork, !policy.doNotDisturb, verdict != .notYet,
          settings.canRingPhone,
          await calls.obstacle != .callInProgress
        else { return }
        stages[key] = .settled(await notify(about: session, because: .finished) ?? .nothingAsked)
      case .warned(let since):
        if case .held = verdict {
          standDown(key)
          await consider(session, presence: presence, settings: settings, at: now)
        } else {
          await ringOrStandDown(
            for: key,
            warnedAt: since,
            presence: presence,
            policy: policy,
            at: now
          )
        }
      case .ringing(let call):
        await follow(call, for: key, of: session)
      case .settled(let outlook):
        outlooks[session.key] = outlook
    }
  }

  /// Puts a turn to the classifier, once, when a ring or a notification could follow from what it
  /// says.
  private func judgeIfItMatters(
    _ turn: FinishedTurn,
    as key: TurnKey,
    of session: SessionSummary,
    verdict: AwayPolicy.Verdict,
    settings: HelperSettings
  ) async {
    guard !judged.contains(key), stages[key]?.isOpenToJudgment ?? true,
      await couldReachPhone(about: key, verdict: verdict, settings: settings)
    else { return }
    let stage = await stage(after: turn, of: session, judgedBy: classifier)
    // The person may have acted on the turn while the classifier was judging it.
    guard stages[key]?.isOpenToJudgment ?? true else { return }
    stages[key] = stage
    judged.insert(key)
  }

  private func couldReachPhone(
    about key: TurnKey,
    verdict: AwayPolicy.Verdict,
    settings: HelperSettings
  ) async -> Bool {
    guard verdict != .notYet, !settings.away.doNotDisturb, settings.canRingPhone,
      await calls.obstacle == nil
    else { return false }
    return await !calls.hasSettled(turn: key.turn, of: key.session)
  }

  /// Where a turn stands on what a classifier says of it.
  private func stage(
    after turn: FinishedTurn,
    of session: SessionSummary,
    judgedBy classifier: any TurnClassifying
  ) async -> Stage {
    switch await classifier.need(after: turn, in: session.workingDirectory) {
      case .question, .blocked: .asking
      case .done: .finished
      case .stillWorking: .settled(.nothingAsked)
    }
  }

  private func act(
    on verdict: AwayPolicy.Verdict,
    for key: TurnKey,
    of session: SessionSummary,
    policy: AwayPolicy,
    at now: Date
  ) async {
    switch verdict {
      case .notYet:
        outlooks[session.key] = .waitingForAbsence
      case .held(let hold):
        outlooks[session.key] = await tell(of: hold, for: key, of: session)
      case .ring:
        if await calls.hasSettled(turn: key.turn, of: key.session) {
          stages[key] = .settled(.alreadyRung)
          outlooks[session.key] = .alreadyRung
          return
        }
        if let obstacle = await calls.obstacle {
          outlooks[session.key] = await tell(of: obstacle, for: key, of: session)
          return
        }
        outlooks[session.key] = .ringing
        if isLeaving {
          await ringUnasked(for: key)
        } else {
          startWarning(for: key, at: now, lasting: .seconds(policy.warningSeconds))
        }
    }
  }

  private func startWarning(for key: TurnKey, at now: Date, lasting warningTime: Duration) {
    guard warning == nil else { return }
    stages[key] = .warned(since: now)
    warning = Warning(
      session: key.session,
      ringsAt: now + TimeInterval(warningTime.components.seconds)
    )
  }

  /// Rings once the warning has run its course untouched; any input since it began calls it off.
  private func ringOrStandDown(
    for key: TurnKey,
    warnedAt: Date,
    presence: Presence,
    policy: AwayPolicy,
    at now: Date
  ) async {
    let warned = Duration.seconds(now.timeIntervalSince(warnedAt))
    if presence.idle < warned, !presence.isAwayFromScreen {
      standDown(key)
    } else if warned >= .seconds(policy.warningSeconds) {
      warning = nil
      await ringUnasked(for: key)
    }
  }

  private func standDown(_ key: TurnKey) {
    stages[key] = .asking
    warning = nil
  }

  /// Rings for a person who is away; a failure is for the coordinator to report.
  private func ringUnasked(for key: TurnKey) async {
    do {
      try await ring(for: key, isRequested: false)
    } catch {
      Self.log.error("Couldn’t ring the phone: \(error.explanation, privacy: .public)")
    }
  }

  /// Rings the phone. A ring that could not even start leaves the turn as it was, to ring later.
  private func ring(for key: TurnKey, isRequested: Bool) async throws {
    do {
      stages[key] = .ringing(
        try await calls.ring(about: key.session, isRequested: isRequested)
      )
    } catch let error where error.leavesTurnToRingLater {
      stages[key] = .asking
      throw error
    } catch {
      stages[key] = .settled(.alreadyRung)
      throw error
    }
  }

  /// Settles a ring once its outcome is known, telling the phone of one that was missed.
  private func follow(_ call: CallID, for key: TurnKey, of session: SessionSummary) async {
    outlooks[session.key] = .alreadyRung
    switch await calls.fate(of: call) {
      case .pending:
        break
      case .cutOff where calledBack.insert(key).inserted:
        stages[key] = .asking
      case .missed, .cutOff:
        let outlook = await notify(about: session, because: .missedCall) ?? .alreadyRung
        stages[key] = .settled(outlook)
        outlooks[session.key] = outlook
      case .settled:
        stages[key] = .settled(.alreadyRung)
    }
  }
}

// MARK: - Notifying instead

extension AwayMonitor {
  /// Tells the phone once why a turn's ring is held; the turn can still ring when the hold lifts.
  private func tell(of hold: AwayPolicy.Hold, for key: TurnKey, of session: SessionSummary) async
    -> RingOutlook
  {
    guard let reason = NotificationReason(hold) else { return RingOutlook(.held(hold)) }
    if let told = holdOutlooks[key] { return told }
    let outlook = await notify(about: session, because: reason) ?? RingOutlook(.held(hold))
    holdOutlooks[key] = outlook
    return outlook
  }

  /// - Returns: The outlook of a turn the phone was told about, or `nil` when it could not be.
  private func notify(about session: SessionSummary, because reason: NotificationReason) async
    -> RingOutlook?
  {
    guard let phone = await settings.settings.phone else { return nil }
    do {
      try await notifier.notify(PhoneNotice(reason, about: session), phone: phone)
      return .notified(reason)
    } catch {
      Self.log.error("Couldn’t notify the phone: \(error.explanation, privacy: .public)")
      return nil
    }
  }
}

// MARK: - Staying awake

extension AwayMonitor {
  private func holdWake(for waiting: [SessionSummary], canRingPhone: Bool, at now: Date) async {
    var unanswered = waiting.filter { mayYetRing($0, canRingPhone: canRingPhone) }
      .compactMap(\.finishedTurn)
    if await wake.isOnBattery {
      unanswered = unanswered.filter {
        Duration.seconds(now.timeIntervalSince($0.endedAt)) < Self.batteryWakeLimit
      }
    }
    if unanswered.isEmpty {
      await wake.allowSleep()
    } else {
      await wake.keepAwake()
    }
  }

  /// Whether a session's turn may still ring the phone, counting one that looks finished but that
  /// the classifier has yet to judge.
  private func mayYetRing(_ session: SessionSummary, canRingPhone: Bool) -> Bool {
    guard let key = Self.key(of: session) else { return false }
    return switch stages[key] {
      case .asking, .warned: true
      case .finished: canRingPhone && !judged.contains(key)
      case .ringing, .settled, nil: false
    }
  }
}

// MARK: - Coming back

extension AwayMonitor {
  /// Ends "leaving" once the person is seen at the Mac after the time they had to wrap up.
  private func noteReturn(_ presence: Presence, at now: Date) {
    guard let leftAt, Duration.seconds(now.timeIntervalSince(leftAt)) > Self.leavingGrace else {
      return
    }
    if isAtMac(presence) { self.leftAt = nil }
  }

  /// Stops the phone ringing when the session no longer waits or the person is back at the Mac.
  private func callOffRing(unlessNeededBy waiting: [SessionSummary], presence: Presence) async {
    guard let ringing = await calls.ringingAbout else { return }
    if !waiting.contains(where: { $0.key == ringing }) {
      await calls.stopRinging(because: .noLongerNeeded)
    } else if isAtMac(presence) {
      await calls.stopRinging(because: .returnedToMac)
    }
  }

  private func isAtMac(_ presence: Presence) -> Bool {
    !presence.isAwayFromScreen && presence.idle < Self.atMac
  }

  private func forgetTurns(notIn waiting: [SessionSummary]) {
    let current = Set(waiting.compactMap(Self.key))
    if let warning,
      !current.contains(where: { $0.session == warning.session && stages[$0]?.isWarning == true })
    {
      self.warning = nil
    }
    stages = stages.filter { current.contains($0.key) }
    judged.formIntersection(current)
    calledBack.formIntersection(current)
    holdOutlooks = holdOutlooks.filter { current.contains($0.key) }
    outlooks = outlooks.filter { outlook in waiting.contains { $0.key == outlook.key } }
  }
}

// MARK: - Bookkeeping

extension AwayMonitor {
  /// The turn the Mac is warning about.
  private var warnedTurn: TurnKey? {
    stages.first(where: \.value.isWarning)?.key
  }

  private struct TurnKey: Hashable {
    let session: SessionKey
    let turn: String
  }

  /// How far a finished turn has come toward a phone call.
  private enum Stage {
    /// It needs the person, and the phone has not been rung.
    case asking

    /// It asks nothing, and the phone is told so once the person is away, if they want to hear of
    /// finished work.
    case finished

    case warned(since: Date)

    /// The phone was rung and the outcome is not yet known.
    case ringing(CallID)

    /// Nothing more happens for it; a turn gets one ring.
    case settled(RingOutlook)

    /// Whether nothing has yet been done about it that another judgment would undo.
    var isOpenToJudgment: Bool {
      switch self {
        case .asking, .finished: true
        case .warned, .ringing, .settled: false
      }
    }

    var isWarning: Bool {
      if case .warned = self { true } else { false }
    }
  }
}

/// Rings the phone and takes a ring back.
protocol PhoneRinging: Sendable {
  /// The session an unanswered ring is about, if the phone is ringing because the person is away.
  var ringingAbout: SessionKey? { get async }

  /// What would keep a ring from starting now, if anything.
  var obstacle: AwayPolicy.Hold? { get async }

  /// - Parameter isRequested: Whether the person asked for the call, so that being at the Mac is
  ///   no reason to stop it.
  func ring(about subject: SessionKey?, isRequested: Bool) async throws -> CallID

  /// What has become of a call that ``ring(about:isRequested:)`` placed.
  func fate(of call: CallID) async -> RingFate

  /// Whether the latest call dealt with this turn of a session, so the person has heard of it.
  func hasSettled(turn: String, of session: SessionKey) async -> Bool

  func stopRinging(because reason: CallCancellation) async
}

/// What became of a ring.
enum RingFate: Sendable {
  /// It is still ringing, or was answered and the call goes on.
  case pending

  /// The person declined it or did not answer.
  case missed

  /// The phone could not ring or connect, or the call was lost before it was done.
  case cutOff

  case settled
}
