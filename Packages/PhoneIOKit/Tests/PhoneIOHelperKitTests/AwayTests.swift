import Foundation
import PhoneIOCore
import Testing

@testable import PhoneIOHelperKit

struct `Deciding when to ring` {
  private static let noon = 12

  private static func presence(locked: Bool, idle: Int, microphone: Bool = false) -> Presence {
    Presence(
      isScreenLocked: locked,
      isDisplayAsleep: false,
      idle: .seconds(idle),
      isMicrophoneInUse: microphone
    )
  }

  @Test(arguments: [
    (true, 90, 60, AwayPolicy.Verdict.ring),
    (true, 89, 60, .notYet),
    (true, 90, 59, .notYet),
    (false, 600, 299, .notYet),
    (false, 0, 300, .ring)
  ])
  func `waits longer while the screen is unlocked than while it is locked`(
    locked: Bool,
    waited: Int,
    idle: Int,
    expected: AwayPolicy.Verdict
  ) {
    let verdict = AwayPolicy().verdict(
      waited: .seconds(waited),
      presence: Self.presence(locked: locked, idle: idle),
      isLeaving: false,
      hour: Self.noon
    )

    #expect(verdict == expected)
  }

  @Test(arguments: [
    (false, 19, false, AwayPolicy.Verdict.notYet),
    (false, 20, false, .ring),
    (true, 0, false, .ring),
    (true, 60, true, .held(.microphoneInUse))
  ])
  func `rings sooner for a person who said they were leaving, but never into a meeting`(
    locked: Bool,
    idle: Int,
    microphone: Bool,
    expected: AwayPolicy.Verdict
  ) {
    let verdict = AwayPolicy().verdict(
      waited: .zero,
      presence: Self.presence(locked: locked, idle: idle, microphone: microphone),
      isLeaving: true,
      hour: Self.noon
    )

    #expect(verdict == expected)
  }

  @Test(arguments: [(21, false), (22, true), (3, true), (7, true), (8, false)])
  func `stays quiet overnight`(hour: Int, isQuiet: Bool) {
    let away = Self.presence(locked: true, idle: 3_600)

    let verdict = AwayPolicy().verdict(
      waited: .seconds(3_600),
      presence: away,
      isLeaving: false,
      hour: hour
    )

    #expect(verdict == (isQuiet ? .held(.quietHours) : .ring))
  }
}

struct `Ringing for a waiting session` {
  private static let folder = "/tmp/phoneio-tests/Rocket"
  private static let key = SessionKey(product: .claudeCode, id: "abc")

  /// Noon, so that quiet hours never apply.
  private static let turnEnd =
    Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: .now) ?? .now

  private static let away = Presence(
    isScreenLocked: true,
    isDisplayAsleep: false,
    idle: .seconds(600),
    isMicrophoneInUse: false
  )

  private static func session(
    answer: String = "Postgres or SQLite?",
    status: SessionStatus = .waiting
  ) -> SessionSummary {
    SessionSummary(
      key: key,
      workingDirectory: folder,
      status: status,
      finishedTurn: FinishedTurn(id: "turn-7", answer: answer, endedAt: turnEnd)
    )
  }

  private static func atDesk(idle seconds: Int) -> Presence {
    Presence(
      isScreenLocked: false,
      isDisplayAsleep: false,
      idle: .seconds(seconds),
      isMicrophoneInUse: false
    )
  }

  private static func after(_ seconds: TimeInterval) -> Date {
    turnEnd.addingTimeInterval(seconds)
  }

  @Test
  func `warns on the Mac, then rings once, when the person stays away`() async throws {
    let fixture = try await AwayFixture(waiting: Self.session(), presence: Self.away)

    await fixture.monitor.evaluate(at: Self.after(100))
    #expect(await fixture.monitor.warning?.session == Self.key)
    #expect(await fixture.ringer.rings.isEmpty)

    await fixture.monitor.evaluate(at: Self.after(120))
    await fixture.monitor.evaluate(at: Self.after(300))
    #expect(await fixture.ringer.rings == [Self.key])
    #expect(await fixture.monitor.warning == nil)
  }

  @Test
  func `calls the ring off when the Mac is touched during the warning`() async throws {
    let fixture = try await AwayFixture(waiting: Self.session(), presence: Self.away)
    await fixture.monitor.evaluate(at: Self.after(100))

    await fixture.presence.set(
      Presence(
        isScreenLocked: false,
        isDisplayAsleep: false,
        idle: .seconds(2),
        isMicrophoneInUse: false
      )
    )
    await fixture.monitor.evaluate(at: Self.after(120))

    #expect(await fixture.ringer.rings.isEmpty)
    #expect(await fixture.monitor.warning == nil)
  }

  @Test
  func `takes a wait of nothing as the least that shows the person has gone`() async throws {
    let settings = #"{"unlockedIdleSeconds":0,"leavingIdleSeconds":0,"warningSeconds":0}"#
    let fixture = try await AwayFixture(
      waiting: Self.session(),
      presence: Self.atDesk(idle: 9),
      policy: try JSONDecoder().decode(AwayPolicy.self, from: Data(settings.utf8))
    )

    await fixture.monitor.evaluate(at: Self.after(9))
    #expect(await fixture.monitor.warning == nil)

    await fixture.monitor.setLeaving(true, at: Self.after(9))
    await fixture.monitor.evaluate(at: Self.after(9))
    #expect(await fixture.ringer.rings.isEmpty)

    await fixture.presence.set(Self.atDesk(idle: 10))
    await fixture.monitor.evaluate(at: Self.after(10))
    await fixture.monitor.evaluate(at: Self.after(11))
    #expect(await fixture.ringer.rings == [Self.key])
    #expect(await fixture.ringer.stops.isEmpty)
  }

  @Test
  func `rings once the spending limit that held the ring lifts`() async throws {
    let fixture = try await AwayFixture(waiting: Self.session(), presence: Self.away)
    await fixture.ringer.block(by: .spendingLimitReached)

    await fixture.monitor.evaluate(at: Self.after(100))
    await fixture.monitor.evaluate(at: Self.after(200))
    #expect(await fixture.monitor.warning == nil)
    #expect(await fixture.notifier.notices.map(\.offersCallBack) == [false])

    await fixture.ringer.block(by: nil)
    await fixture.monitor.evaluate(at: Self.after(300))
    await fixture.monitor.evaluate(at: Self.after(320))
    #expect(await fixture.ringer.rings == [Self.key])
  }

  @Test
  func `waits for a call to end before it warns about another session`() async throws {
    let fixture = try await AwayFixture(waiting: Self.session(), presence: Self.away)
    await fixture.ringer.block(by: .callInProgress)

    await fixture.monitor.evaluate(at: Self.after(100))
    await fixture.monitor.evaluate(at: Self.after(200))
    #expect(await fixture.monitor.warning == nil)
    #expect(await fixture.notifier.notices.isEmpty)

    await fixture.ringer.block(by: nil)
    await fixture.monitor.evaluate(at: Self.after(300))
    #expect(await fixture.monitor.warning?.session == Self.key)
  }

  @Test
  func `says why a call asked for can’t start, and leaves the turn to ring later`() async throws {
    let fixture = try await AwayFixture(waiting: Self.session(), presence: Self.away)
    await fixture.monitor.evaluate(at: Self.after(100))
    await fixture.ringer.block(by: .spendingLimitReached)

    await #expect(throws: CallError.spendingLimitReached) {
      try await fixture.monitor.ringWithoutWaiting()
    }

    await fixture.ringer.block(by: nil)
    await fixture.monitor.evaluate(at: Self.after(200))
    await fixture.monitor.evaluate(at: Self.after(220))
    #expect(await fixture.ringer.rings == [Self.key])
  }

  @Test
  func `calls the ring off when the person says they are here`() async throws {
    let fixture = try await AwayFixture(waiting: Self.session(), presence: Self.away)
    await fixture.monitor.evaluate(at: Self.after(100))

    await fixture.monitor.callOffWarning()

    #expect(await fixture.monitor.warning == nil)
    #expect(await fixture.ringer.rings.isEmpty)
  }

  @Test
  func `rings at once, as a call the person asked for, when they don’t want to wait`() async throws
  {
    let fixture = try await AwayFixture(waiting: Self.session(), presence: Self.away)
    await fixture.monitor.evaluate(at: Self.after(100))

    try await fixture.monitor.ringWithoutWaiting()
    await fixture.monitor.evaluate(at: Self.after(120))

    #expect(await fixture.monitor.warning == nil)
    #expect(await fixture.ringer.rings == [Self.key])
    #expect(await fixture.ringer.requested == 1)
  }

  @Test
  func `rings unwarned twenty seconds after a person who said they were leaving goes idle`()
    async throws
  {
    let fixture = try await AwayFixture(waiting: Self.session(), presence: Self.atDesk(idle: 5))
    await fixture.monitor.setLeaving(true, at: Self.after(-30))

    await fixture.monitor.evaluate(at: Self.after(0))
    #expect(await fixture.ringer.rings.isEmpty)
    #expect(await fixture.monitor.warning == nil)

    await fixture.presence.set(Self.atDesk(idle: 20))
    await fixture.monitor.evaluate(at: Self.after(15))
    #expect(await fixture.ringer.rings == [Self.key])
  }

  @Test(arguments: [true, false])
  func `never rings for a turn that asks nothing, and notifies of it only when asked to`(
    notifiesOfFinishedWork: Bool
  ) async throws {
    var policy = AwayPolicy()
    policy.notifiesOfFinishedWork = notifiesOfFinishedWork
    let atTheMac = Presence(
      isScreenLocked: false,
      isDisplayAsleep: false,
      idle: .seconds(1),
      isMicrophoneInUse: false
    )
    let fixture = try await AwayFixture(
      waiting: Self.session(answer: "Done. All tests pass."),
      presence: atTheMac,
      policy: policy
    )

    await fixture.monitor.evaluate(at: Self.after(50))
    #expect(await fixture.notifier.notices.isEmpty)

    await fixture.presence.set(Self.away)
    await fixture.monitor.evaluate(at: Self.after(100))
    await fixture.monitor.evaluate(at: Self.after(200))

    #expect(await fixture.ringer.rings.isEmpty)
    #expect(
      await fixture.notifier.notices.map(\.offersCallBack)
        == (notifiesOfFinishedWork ? [false] : [])
    )
  }

  @Test
  func `neither rings nor notifies a person who asked not to be disturbed`() async throws {
    var policy = AwayPolicy()
    (policy.doNotDisturb, policy.notifiesOfFinishedWork) = (true, true)
    let fixture = try await AwayFixture(
      waiting: Self.session(),
      presence: Self.away,
      policy: policy
    )

    await fixture.monitor.evaluate(at: Self.after(100))
    await fixture.monitor.evaluate(at: Self.after(200))

    #expect(await fixture.ringer.rings.isEmpty)
    #expect(await fixture.notifier.notices.isEmpty)
    #expect(await fixture.monitor.status().outlooks[Self.key] == .heldByDoNotDisturb)
  }

  @Test(arguments: [
    Unreachable.personAtTheMac, .doNotDisturb, .noPhone, .spendingLimit, .callInProgress,
    .turnAlreadyDealtWith
  ])
  func `asks the classifier only once a ring or a notification could follow`(
    _ state: Unreachable
  ) async throws {
    var policy = AwayPolicy()
    policy.doNotDisturb = state == .doNotDisturb
    let classifier = RecordingClassifier()
    let fixture = try await AwayFixture(
      waiting: Self.session(),
      presence: state == .personAtTheMac ? Self.atDesk(idle: 1) : Self.away,
      policy: policy,
      classifier: classifier
    )
    try await state.arrange(fixture)

    await fixture.monitor.evaluate(at: Self.after(100))
    await fixture.monitor.evaluate(at: Self.after(200))
    #expect(await classifier.asked == 0)

    // A turn the latest call dealt with never rings, so there is nothing to lift.
    guard state != .turnAlreadyDealtWith else { return }
    try await state.lift(fixture)
    await fixture.monitor.evaluate(at: Self.after(300))
    await fixture.monitor.evaluate(at: Self.after(320))

    #expect(await classifier.asked == 1)
    #expect(await fixture.ringer.rings == [Self.key])
  }

  @Test
  func `stays awake for a turn that looks finished until the classifier has judged it`()
    async throws
  {
    let classifier = RecordingClassifier(answering: .done)
    let fixture = try await AwayFixture(
      waiting: Self.session(answer: "Done. All tests pass."),
      presence: Self.atDesk(idle: 1),
      classifier: classifier
    )

    await fixture.monitor.evaluate(at: Self.after(50))
    #expect(await fixture.wake.isHeld)

    await fixture.presence.set(Self.away)
    await fixture.monitor.evaluate(at: Self.after(100))

    #expect(await classifier.asked == 1)
    #expect(await !fixture.wake.isHeld)
  }

  @Test
  func `notifies once when quiet hours hold a ring`() async throws {
    let fixture = try await AwayFixture(waiting: Self.session(), presence: Self.away)
    let elevenAtNight: TimeInterval = 11 * 3_600

    await fixture.monitor.evaluate(at: Self.after(elevenAtNight))
    await fixture.monitor.evaluate(at: Self.after(elevenAtNight + 60))

    #expect(await fixture.ringer.rings.isEmpty)
    #expect(await fixture.notifier.notices.map(\.offersCallBack) == [true])
    #expect(await fixture.monitor.status().outlooks[Self.key] == .notified(.quietHours))
  }

  @Test
  func `offers to call back after a missed call`() async throws {
    let fixture = try await AwayFixture(waiting: Self.session(), presence: Self.away)
    await fixture.monitor.evaluate(at: Self.after(100))
    await fixture.monitor.evaluate(at: Self.after(120))

    await fixture.ringer.miss()
    await fixture.monitor.evaluate(at: Self.after(170))
    await fixture.monitor.evaluate(at: Self.after(180))

    #expect(await fixture.notifier.notices.map(\.offersCallBack) == [true])
    #expect(await fixture.monitor.status().outlooks[Self.key] == .notified(.missedCall))
  }

  @Test
  func `rings once more after a call that was cut off, then offers a call back`() async throws {
    let fixture = try await AwayFixture(waiting: Self.session(), presence: Self.away)
    await fixture.monitor.evaluate(at: Self.after(100))
    await fixture.monitor.evaluate(at: Self.after(120))

    await fixture.ringer.cutOff()
    for seconds in [170.0, 180, 300] { await fixture.monitor.evaluate(at: Self.after(seconds)) }
    #expect(await fixture.ringer.rings == [Self.key, Self.key])
    #expect(await fixture.notifier.notices.isEmpty)

    await fixture.monitor.evaluate(at: Self.after(310))
    #expect(await fixture.notifier.notices.map(\.offersCallBack) == [true])
    #expect(await fixture.ringer.rings.count == 2)
  }

  @Test
  func `does not ring about a turn the latest call already dealt with`() async throws {
    let fixture = try await AwayFixture(waiting: Self.session(), presence: Self.away)
    await fixture.ringer.settle(turn: "turn-7", of: Self.key)

    await fixture.monitor.evaluate(at: Self.after(100))
    await fixture.monitor.evaluate(at: Self.after(300))

    #expect(await fixture.ringer.rings.isEmpty)
    #expect(await fixture.monitor.warning == nil)
  }

  @Test
  func `lets a Mac on battery sleep once a turn has waited an hour`() async throws {
    let fixture = try await AwayFixture(waiting: Self.session(), presence: Self.atDesk(idle: 5))

    await fixture.monitor.evaluate(at: Self.after(3_599))
    #expect(await fixture.wake.isHeld)

    await fixture.monitor.evaluate(at: Self.after(3_600))
    #expect(await !fixture.wake.isHeld)
  }

  @Test
  func `leaves the phone alone for a project that is not shared with calls`() async throws {
    let fixture = try await AwayFixture(
      waiting: Self.session(),
      presence: Self.away,
      sharesProject: false
    )

    await fixture.monitor.evaluate(at: Self.after(100))
    await fixture.monitor.evaluate(at: Self.after(200))

    #expect(await fixture.ringer.rings.isEmpty)
  }

  @Test
  func `stops the phone ringing once the session has its answer`() async throws {
    let fixture = try await AwayFixture(waiting: Self.session(), presence: Self.away)
    await fixture.monitor.evaluate(at: Self.after(100))
    await fixture.monitor.evaluate(at: Self.after(120))

    await fixture.sessions.set([Self.session(status: .working)])
    await fixture.monitor.evaluate(at: Self.after(125))

    #expect(await fixture.ringer.stops == [.noLongerNeeded])
  }
}

/// An away monitor over scripted sessions, a scripted presence and a ringer that records.
struct AwayFixture {
  let sessions: ScriptedSessions
  let presence: ScriptedPresence
  let ringer = RecordingRinger()
  let notifier = RecordingNotifier()
  let wake = RecordingWake()
  let settings: SettingsStore
  let monitor: AwayMonitor

  init(
    waiting: SessionSummary,
    presence: Presence,
    sharesProject: Bool = true,
    policy: AwayPolicy = .init(),
    classifier: any TurnClassifying = ClosingWordsClassifier()
  ) async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    settings = SettingsStore(paths: HelperPaths(directory: directory))
    try await settings.update {
      $0.phone = CallFixture.phone
      $0.away = policy
      if sharesProject { $0.projects = [waiting.workingDirectory] }
    }
    sessions = ScriptedSessions(summaries: [waiting])
    self.presence = ScriptedPresence(presence)
    monitor = AwayMonitor(
      sessions: sessions,
      calls: ringer,
      presence: self.presence,
      classifier: classifier,
      notifier: notifier,
      wake: wake,
      settings: settings,
      tick: .seconds(1)
    )
  }
}

/// A state in which nothing can reach the phone, until it lifts.
enum Unreachable: Sendable {
  case personAtTheMac, doNotDisturb, noPhone, spendingLimit, callInProgress, turnAlreadyDealtWith

  func arrange(_ fixture: AwayFixture) async throws {
    switch self {
      case .noPhone:
        try await fixture.settings.update { $0.phone = nil }
        await fixture.ringer.block(by: .noPhone)
      case .spendingLimit: await fixture.ringer.block(by: .spendingLimitReached)
      case .callInProgress: await fixture.ringer.block(by: .callInProgress)
      case .turnAlreadyDealtWith:
        await fixture.ringer.settle(turn: "turn-7", of: SessionKey(product: .claudeCode, id: "abc"))
      case .personAtTheMac, .doNotDisturb: break
    }
  }

  func lift(_ fixture: AwayFixture) async throws {
    try await fixture.settings.update {
      $0.phone = CallFixture.phone
      $0.away.doNotDisturb = false
    }
    await fixture.ringer.block(by: nil)
    await fixture.presence.set(
      Presence(
        isScreenLocked: true,
        isDisplayAsleep: false,
        idle: .seconds(600),
        isMicrophoneInUse: false
      )
    )
  }
}

/// Counts the turns it is asked to judge.
actor RecordingClassifier: TurnClassifying {
  private(set) var asked = 0
  private let answer: TurnNeed

  init(answering answer: TurnNeed = .question) {
    self.answer = answer
  }

  func need(after _: FinishedTurn, in _: String) -> TurnNeed {
    asked += 1
    return answer
  }
}

actor ScriptedPresence: PresenceSensing {
  private var current: Presence

  init(_ presence: Presence) {
    current = presence
  }

  func set(_ presence: Presence) {
    current = presence
  }

  func presence() -> Presence {
    current
  }
}

/// Stands in for the phone: it rings until told to stop.
actor RecordingRinger: PhoneRinging {
  private(set) var rings: [SessionKey?] = []

  /// How many of the rings the person asked for.
  private(set) var requested = 0
  private(set) var stops: [CallCancellation] = []
  private(set) var ringingAbout: SessionKey?

  /// What keeps rings from starting, if anything.
  private(set) var obstacle: AwayPolicy.Hold?

  private var fate = RingFate.pending

  /// The turns the latest call dealt with.
  private var settled: [SessionKey: String] = [:]

  func block(by obstacle: AwayPolicy.Hold?) {
    self.obstacle = obstacle
  }

  /// Has the ring go unanswered.
  func miss() {
    fate = .missed
    ringingAbout = nil
  }

  /// Has the call be lost before it is done.
  func cutOff() {
    fate = .cutOff
    ringingAbout = nil
  }

  /// Has the latest call have dealt with a turn of a session.
  func settle(turn: String, of session: SessionKey) {
    settled[session] = turn
  }

  func hasSettled(turn: String, of session: SessionKey) -> Bool {
    settled[session] == turn
  }

  func fate(of _: CallID) -> RingFate {
    fate
  }

  func ring(about subject: SessionKey?, isRequested: Bool) throws -> CallID {
    if obstacle == .spendingLimitReached { throw CallError.spendingLimitReached }
    rings.append(subject)
    if isRequested { requested += 1 }
    ringingAbout = subject
    return CallID()
  }

  func stopRinging(because reason: CallCancellation) {
    stops.append(reason)
    ringingAbout = nil
  }
}

actor RecordingNotifier: PhoneNotifying {
  private(set) var notices: [PhoneNotice] = []

  func notify(_ notice: PhoneNotice, phone _: PhoneRegistration) {
    notices.append(notice)
  }
}

/// A Mac on battery that records whether it is held awake.
actor RecordingWake: WakeHolding {
  private(set) var isHeld = false
  let isOnBattery = true

  func keepAwake() {
    isHeld = true
  }

  func allowSleep() {
    isHeld = false
  }
}
