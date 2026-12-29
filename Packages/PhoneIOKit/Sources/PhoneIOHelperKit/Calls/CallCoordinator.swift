public import Foundation
public import PhoneIOCore

/// Places calls to the paired phone and connects each answered call to a voice session.
public actor CallCoordinator {
  private static let caller = "PhoneIO"

  private let link: PhoneLink
  private let settings: SettingsStore
  private let sessions: any SessionAnswering
  private let consultant: any SessionConsulting
  private let push: any PushSending
  private let voice: any VoiceService
  private let rehearsals: (any VoiceRehearsing)?
  private let ledger: SpendingLedger?
  private let drafts: DraftLedger
  private let speech: any SpeechSynthesizing
  private let timings: Timings
  private let macName: String

  private let phase = Broadcast(CallPhase.idle)

  private var call: Call? {
    didSet { phase.send(currentPhase) }
  }
  private var isPhoneUnlocked = false

  /// The turn of each session the latest call dealt with.
  private var settledTurns: [SessionKey: String] = [:]

  /// When the latest answered call ended.
  private var latestCallEnded: ContinuousClock.Instant?

  /// The call under way, or else the most recent one.
  public private(set) var latestRecord: CallRecord? {
    didSet { phase.send(currentPhase) }
  }

  private var currentPhase: CallPhase {
    if let call {
      return call.isAnswered ? .underWay(about: call.subject) : .ringing(about: call.subject)
    }
    if case .failed(let reason) = latestRecord?.outcome { return .failed(reason) }
    return .idle
  }

  /// Creates a coordinator that looks up sessions in the registry.
  public init(
    link: PhoneLink,
    settings: SettingsStore,
    registry: SessionRegistry,
    push: any PushSending,
    voice: any VoiceService & VoiceRehearsing,
    ledger: SpendingLedger,
    drafts: DraftLedger = .init(),
    timings: Timings = .init(),
    macName: String = MacName.current
  ) {
    self.init(
      link: link,
      settings: settings,
      sessions: registry,
      consultant: ForkedSessionConsultant(),
      push: push,
      voice: voice,
      rehearsals: voice,
      ledger: ledger,
      drafts: drafts,
      timings: timings,
      macName: macName
    )
  }

  init(
    link: PhoneLink,
    settings: SettingsStore,
    sessions: any SessionAnswering,
    consultant: any SessionConsulting,
    push: any PushSending,
    voice: any VoiceService,
    rehearsals: (any VoiceRehearsing)? = nil,
    ledger: SpendingLedger? = nil,
    drafts: DraftLedger = .init(),
    speech: any SpeechSynthesizing = SaySpeech(),
    timings: Timings = .init(),
    macName: String = MacName.current
  ) {
    self.rehearsals = rehearsals
    self.ledger = ledger
    self.drafts = drafts
    self.speech = speech
    self.link = link
    self.settings = settings
    self.sessions = sessions
    self.consultant = consultant
    self.push = push
    self.voice = voice
    self.timings = timings
    self.macName = macName
  }

  /// Handles the phone's messages until the task is cancelled.
  public func run() async {
    async let departures: Void = endCallsThePhoneLeaves()
    for await message in link.messages {
      await handle(message)
    }
    await departures
  }

  /// Ends an answered call whose phone drops off the link and stays off, so that no voice
  /// session is left running with nobody on it.
  private func endCallsThePhoneLeaves() async {
    for await _ in link.departures {
      guard let call, call.isAnswered, call.caller == nil else { continue }
      try? await Task.sleep(for: timings.reconnection)
      guard self.call?.id == call.id, await !link.isConnected else { continue }
      finish(call.id, as: .cancelled(.phoneUnreachable))
    }
  }

  /// Where the helper stands with calls, now and each time that changes.
  nonisolated public func phases() -> AsyncStream<CallPhase> {
    phase.updates()
  }

  /// Rings the paired phone because the person asked for a call, wherever they are.
  ///
  /// - Parameter subject: The session the call is about; when `nil`, the one waiting session.
  /// - Throws: ``PushError/noPhone``, or an error that says another call is under way or the day's
  ///   spending limit is reached, when no call could start; otherwise the reason the push failed.
  @discardableResult
  public func ring(about subject: SessionKey? = nil) async throws -> CallID {
    try await ring(about: subject, isRequested: true)
  }

  /// Rings the paired phone.
  ///
  /// - Parameter isRequested: Whether the person asked for the call, so that being at the Mac is
  ///   no reason to stop it.
  func ring(about subject: SessionKey?, isRequested: Bool) async throws -> CallID {
    guard call == nil else { throw CallError.callInProgress }
    guard await spending().allowsCalls else { throw CallError.spendingLimitReached }
    let settings = await settings.settings
    guard let phone = settings.phone, phone.pushToken != nil else { throw PushError.noPhone }
    guard settings.canRingPhone else {
      await askForRelayGrantIfNeeded()
      throw PushError.notRegisteredWithRelay
    }
    let id = begin(CallID(), isAnswered: false, subject: subject)
    call?.isRequested = isRequested
    do {
      try await push.ring(CallAnnouncement(call: id, caller: Self.caller), phone: phone)
    } catch {
      finish(id, as: .failed(error.explanation))
      await askForRelayGrantIfNeeded()
      throw error
    }
    call?.ringTimeout = Task {
      try? await Task.sleep(for: timings.ring)
      if !Task.isCancelled { await cancel(id, because: .unanswered) }
    }
    return id
  }

  func handle(_ message: PhoneMessage) async {
    switch message {
      case .registered(let phone):
        _ = try? await settings.update { $0.phone = phone.keepingGrant(of: $0.phone) }
        await askForRelayGrantIfNeeded()
        await link.send(.sessions(await sessions.summaries))
        await call?.conversation?.resync()
      case .unlocked(let isUnlocked):
        isPhoneUnlocked = isUnlocked
        guard let call, let conversation = call.conversation else { return }
        await conclude(call.id, ifFinished: await conversation.setPhoneUnlocked(isUnlocked))
      case let .sendTapped(id, draft, isAuthenticated):
        guard call?.id == id, let conversation = call?.conversation else {
          await sendLeftover(draft, of: id, isAuthenticated: isAuthenticated)
          return
        }
        await conclude(
          id,
          ifFinished: await conversation.tapped(draft: draft, isAuthenticated: isAuthenticated)
        )
      case let .callRequested(id, subject):
        if call != nil {
          await link.send(.cancelled(id, .busy))
        } else if await spending().allowsCalls {
          begin(id, isAnswered: true, subject: subject)
        } else {
          await link.send(.cancelled(id, .spendingLimitReached))
        }
      case let .offered(id, sdp):
        guard call?.id == id else { return }
        call?.offer = sdp
        connectIfReady()
      case .answered(let id):
        guard call?.id == id else { return }
        call?.isAnswered = true
        call?.ringTimeout?.cancel()
        connectIfReady()
      case let .ended(id, ending):
        guard call?.id == id else { return }
        finish(id, as: .ended(ending))
    }
  }

  public struct Timings: Sendable {
    /// How long the phone may ring before the helper gives up.
    public var ring: Duration = .seconds(45)

    /// How long the voice has to say goodbye once the instruction is sent.
    public var farewell: Duration = .seconds(8)

    /// How long a phone that dropped off the link has to come back before its call ends.
    public var reconnection: Duration = .seconds(30)

    /// How long the line stays open, with everything dealt with, for an agent that is at work on
    /// an instruction from the call to come straight back.
    public var followUp: Duration = .seconds(45)

    var followUpPoll: Duration = .seconds(1)

    /// How long after an answered call the phone is left alone before it rings unasked again.
    public var breather: Duration = .seconds(30)

    public init() {}
  }
}

// MARK: - A call's life

extension CallCoordinator {
  @discardableResult
  private func begin(_ id: CallID, isAnswered: Bool, subject: SessionKey? = nil) -> CallID {
    call = Call(id: id, isAnswered: isAnswered, subject: subject)
    latestRecord = CallRecord(id: id, startedAt: .now)
    settledTurns = [:]
    return id
  }

  /// Starts the voice session once the person has answered and the phone has made its offer.
  private func connectIfReady() {
    guard let call, call.isAnswered, let offer = call.offer, call.connecting == nil else { return }
    self.call?.connecting = Task { await connect(call.id, offer: offer) }
  }

  private func connect(_ id: CallID, offer: String) async {
    do {
      let subject = await subject(of: id)
      let sharesProject = await sharesProject(of: subject)
      let session = try await voice.startSession(
        offer: offer,
        briefing: await briefing(about: subject, sharesProject: sharesProject)
      )
      guard call?.id == id else {
        await session.close()
        return
      }
      call?.session = session
      call?.conversation = await conversation(
        about: subject,
        in: id,
        over: session,
        sharesProject: sharesProject,
        isPhoneUnlocked: isPhoneUnlocked
      )
      latestRecord?.subject = subject?.key
      if let subject { await link.send(.discussing(id, subject.key)) }
      await link.send(.connected(id, sdp: session.sdpAnswer))
      await follow(session, of: id)
    } catch {
      await link.send(.cancelled(id, .voiceUnavailable))
      finish(id, as: .failed(error.explanation))
    }
  }

  /// Acts on the session's events until it closes; the last of them, after the call has ended,
  /// still bring the final count of what the call used.
  private func follow(_ session: any VoiceSession, of id: CallID) async {
    var usage = CallRecord.Usage()
    defer { Task { [usage] in await ledger?.record(usage) } }
    for await event in session.events {
      usage.count(event)
      if latestRecord?.id == id { latestRecord?.usage = usage }
      guard let call, call.id == id else { continue }
      switch event {
        case .heard(let text):
          latestRecord?.append(text, from: .person)
          await call.conversation?.heard(text)
        case .said(let text):
          latestRecord?.append(text, from: .agent)
          await call.conversation?.said(text)
          await call.caller?.agentSpoke()
        case .toolRequested(let request):
          Task { await answer(request, in: id, over: session) }
        case .working(let isWorking):
          await call.caller?.agentIsWorking(isWorking)
          await reportWork(isWorking, in: call)
        case .closed, .failed, .billed, .thought:
          break
      }
    }
    await cancel(id, because: .voiceEnded)
  }

  /// What calls have used and cost today, against the daily limit.
  public func spending() async -> SpendingSummary {
    let policy = await settings.settings.spending
    let usage = await ledger?.usage() ?? .init()
    return .init(
      usage: usage,
      estimatedCostUSD: policy.cost(of: usage),
      dailyLimitUSD: policy.dailyLimitUSD
    )
  }

  /// Sends a draft left over from a call that has ended, on a tap the phone kept until it could
  /// reach the helper. The draft is sent as the helper worded it, under the rule it was drafted
  /// under, and never twice. It goes only as the answer to the turn it was drafted for, so one
  /// drafted for a session that had no finished turn, such as one paused on a question, is not
  /// sent once its call is over.
  private func sendLeftover(_ id: UUID, of call: CallID, isAuthenticated: Bool) async {
    guard let entry = await drafts.entry(for: id), entry.isDelivered || entry.turnID != nil,
      isAuthenticated || !entry.draft.needsTap
    else {
      await link.send(.notSent(call, draft: id))
      return
    }
    guard !entry.isDelivered else {
      await link.send(.sent(call, draft: id))
      return
    }
    switch await sessions.reply(to: entry.request).delivery {
      case .started, .queued:
        await drafts.markDelivered(id)
        await link.send(.sent(call, draft: id))
      case .refused:
        await link.send(.notSent(call, draft: id))
    }
  }

  private func cancel(_ id: CallID, because reason: CallCancellation) async {
    guard call?.id == id else { return }
    await link.send(.cancelled(id, reason))
    finish(id, as: .cancelled(reason))
  }

  private func finish(_ id: CallID, as outcome: CallRecord.Outcome) {
    guard let call, call.id == id else { return }
    self.call = nil
    latestRecord?.outcome = outcome
    if call.isAnswered { latestCallEnded = .now }
    call.ringTimeout?.cancel()
    call.speaking?.cancel()
    Task { [conversation = call.conversation, session = call.session] in
      await conversation?.stop()
      await session?.close()
    }
  }

  /// Tells the phone whether the model behind the voice is at work, so the silence has a reason.
  private func reportWork(_ isWorking: Bool, in call: Call) async {
    if let conversation = call.conversation {
      await conversation.setWorking(isWorking)
    } else {
      await link.send(.lull(call.id, isWorking ? .working : nil))
    }
  }

  private struct Call {
    let id: CallID
    var isAnswered: Bool
    var subject: SessionKey?

    /// Whether the person asked for the call, rather than being rung for being away.
    var isRequested = true
    var offer: String?
    var session: (any VoiceSession)?
    var conversation: CallConversation?
    var connecting: Task<Void, Never>?
    var ringTimeout: Task<Void, Never>?

    /// The stand-in for the person, in a rehearsal.
    var caller: ScriptedCaller?
    var speaking: Task<Void, Never>?
  }
}

// MARK: - Ringing through a relay

extension CallCoordinator {
  /// How long before a grant's end the phone is asked for a fresh one.
  fileprivate static let grantRenewalMargin: TimeInterval = 15 * 24 * 60 * 60

  /// Tells the connected phone which relay to register with, when the helper rings through one
  /// and holds no grant with life left in it.
  func askForRelayGrantIfNeeded() async {
    let settings = await settings.settings
    guard let relay = settings.relay, let phone = settings.phone, phone.needsGrant else { return }
    await link.send(.relay(relay))
  }
}

extension PhoneRegistration {
  fileprivate var needsGrant: Bool {
    guard let relayGrant else { return true }
    return relayGrant.expires.timeIntervalSinceNow < CallCoordinator.grantRenewalMargin
  }

  /// This registration with the grant the helper already holds for the same tokens, when the
  /// phone sent none.
  fileprivate func keepingGrant(of known: Self?) -> Self {
    guard relayGrant == nil, let known, hasSameTokens(as: known) else { return self }
    return with(grant: known.relayGrant)
  }
}

// MARK: - What a call is about

extension CallCoordinator {
  /// The session the call was placed about, or else the one session that is waiting.
  private func subject(of _: CallID) async -> SessionSummary? {
    let summaries = await sessions.summaries
    if let key = call?.subject { return summaries.first { $0.key == key } }
    return summaries.longestWaiting()
  }

  private func sharesProject(of subject: SessionSummary?) async -> Bool {
    guard let subject else { return false }
    return await settings.settings.allows(folder: subject.workingDirectory)
  }

  private func briefing(
    about subject: SessionSummary?,
    sharesProject: Bool
  ) async -> VoiceBriefing {
    guard let subject else { return .testCall(macName: macName) }
    let others = await sessions.summaries.count { $0.status == .waiting && $0.key != subject.key }
    return .about(
      subject,
      macName: macName,
      sharesProject: sharesProject,
      othersWaiting: others
    )
  }

  private func projectTools(for subject: SessionSummary) async -> ProjectTools? {
    await sharesProject(of: subject)
      ? ProjectTools(root: URL(fileURLWithPath: subject.workingDirectory)) : nil
  }

  private func conversation(
    about subject: SessionSummary?,
    in id: CallID,
    over session: any VoiceSession,
    sharesProject: Bool,
    isPhoneUnlocked: Bool
  ) async -> CallConversation? {
    guard let subject else { return nil }
    var gate = InstructionGate(
      allowsSpokenYesWhileLocked: await settings.settings.allowsSpokenYesWhileLocked
    )
    gate.isPhoneUnlocked = isPhoneUnlocked
    var pace = CallConversation.Timings()
    (pace.followUp, pace.followUpPoll) = (timings.followUp, timings.followUpPoll)
    return CallConversation(
      call: id,
      subject: subject,
      voice: session,
      project: sharesProject
        ? ProjectTools(root: URL(fileURLWithPath: subject.workingDirectory)) : nil,
      projects: { [weak self] in await self?.projectTools(for: $0) },
      sessions: sessions,
      consultant: consultant,
      link: link,
      gate: gate,
      drafts: drafts,
      timings: pace,
      whenFinished: { [weak self] in await self?.conclude(id, ifFinished: true) }
    )
  }

  private func answer(_ request: ToolRequest, in id: CallID, over session: any VoiceSession) async {
    guard let call, call.id == id, let conversation = call.conversation else {
      await session.resolve(request, with: "There is nothing to look up in this call.")
      return
    }
    await conclude(id, ifFinished: await conversation.answer(request))
  }

  /// Notes the draft and, once every waiting session is dealt with, lets the voice say goodbye
  /// and ends the call.
  private func conclude(_ id: CallID, ifFinished isFinished: Bool) async {
    guard call?.id == id, let conversation = call?.conversation else { return }
    let (draft, delivery) = await (conversation.draft, conversation.delivery)
    if let draft { latestRecord?.draft = draft }
    latestRecord?.delivery = delivery
    settledTurns = await conversation.settled
    guard isFinished else { return }
    let reason: CallCancellation = await conversation.hasSent ? .instructionSent : .noLongerNeeded
    try? await Task.sleep(for: timings.farewell)
    await cancel(id, because: reason)
  }
}

// MARK: - Rehearsals

extension CallCoordinator {
  /// Places a call the helper answers itself, speaking the lines in turn as the person would.
  ///
  /// Everything else is as in a call to the phone: the same briefing, lookups, read-back and
  /// delivery to the session, and the same charges.
  ///
  /// - Parameters:
  ///   - subject: The session the call is about, if it is about one in particular.
  ///   - lines: What the caller says, in order.
  ///   - isPhoneLocked: Whether the call behaves as one answered on a locked phone.
  /// - Throws: An error that says another call is under way, during one.
  @discardableResult
  public func rehearse(
    about subject: SessionKey? = nil,
    lines: [String],
    isPhoneLocked: Bool = false
  ) async throws -> CallID {
    guard call == nil else { throw CallError.callInProgress }
    guard let rehearsals else { throw CallError.cannotRehearse }
    guard await spending().allowsCalls else { throw CallError.spendingLimitReached }
    let id = begin(CallID(), isAnswered: true, subject: subject)
    let caller = ScriptedCaller(lines: lines, speech: speech)
    call?.caller = caller
    call?.connecting = Task {
      await rehearse(id, with: caller, through: rehearsals, isPhoneUnlocked: !isPhoneLocked)
    }
    return id
  }

  private func rehearse(
    _ id: CallID,
    with caller: ScriptedCaller,
    through rehearsals: any VoiceRehearsing,
    isPhoneUnlocked: Bool
  ) async {
    do {
      let subject = await subject(of: id)
      let sharesProject = await sharesProject(of: subject)
      let session = try await rehearsals.startRehearsal(
        briefing: await briefing(about: subject, sharesProject: sharesProject)
      )
      guard call?.id == id else {
        await session.close()
        return
      }
      call?.session = session
      call?.conversation = await conversation(
        about: subject,
        in: id,
        over: session,
        sharesProject: sharesProject,
        isPhoneUnlocked: isPhoneUnlocked
      )
      latestRecord?.subject = subject?.key
      call?.speaking = Task {
        await caller.converse(over: session)
        if !Task.isCancelled { finish(id, as: .ended(.hungUp)) }
      }
      await follow(session, of: id)
    } catch {
      finish(id, as: .failed(error.explanation))
    }
  }
}

extension CallCoordinator: PhoneRinging {
  var ringingAbout: SessionKey? {
    guard let call, !call.isAnswered, !call.isRequested else { return nil }
    return call.subject
  }

  /// Whether an answered call ended so lately that another ring would come on its heels.
  private var isCatchingBreath: Bool {
    latestCallEnded.map { .now - $0 < timings.breather } ?? false
  }

  var obstacle: AwayPolicy.Hold? {
    get async {
      if call != nil || isCatchingBreath { return .callInProgress }
      if await !settings.settings.canRingPhone { return .noPhone }
      return await spending().allowsCalls ? nil : .spendingLimitReached
    }
  }

  func hasSettled(turn: String, of session: SessionKey) -> Bool {
    settledTurns[session] == turn
  }

  func stopRinging(because reason: CallCancellation) async {
    guard let call, !call.isAnswered else { return }
    await cancel(call.id, because: reason)
  }
}

/// Why a call could not be placed.
enum CallError: LocalizedError, Equatable {
  case callInProgress
  case cannotRehearse
  case spendingLimitReached

  var errorDescription: String? {
    String(localized: "Couldn’t place the call.", bundle: .module)
  }

  var failureReason: String? {
    switch self {
      case .callInProgress:
        String(localized: "Another call is already under way.", bundle: .module)
      case .cannotRehearse:
        String(localized: "This helper’s voice service cannot rehearse calls.", bundle: .module)
      case .spendingLimitReached:
        String(localized: "Today’s calls have reached the spending limit.", bundle: .module)
    }
  }
}
