import Foundation
import PhoneIOCore
import Testing

@testable import PhoneIOHelperKit

/// A coordinator with a connected phone, a recording push sender and a scripted voice service.
struct CallFixture {
  static let grant = RelayGrant(sealed: "sealed", expires: .distantFuture)
  static let phone = PhoneRegistration(name: "iPhone", pushToken: "abcd", relayGrant: grant)
    .withholdingTokens

  let link = PhoneLink()
  let settings: SettingsStore
  let push = RecordingPushSender()
  let voice = ScriptedVoiceService()
  let sessions: ScriptedSessions
  let ledger: SpendingLedger
  let coordinator: CallCoordinator

  private let fromHelper: AsyncStream<HelperMessage>

  /// - Parameters:
  ///   - waiting: The session that is waiting for the person, if any.
  ///   - sharesProject: Whether the waiting session's folder is opted in to calls.
  ///   - followUp: How long a call holds the line for an agent to come straight back.
  init(
    ring: Duration = .seconds(30),
    waiting: SessionSummary? = nil,
    sharesProject: Bool = false,
    followUp: Duration = .zero
  ) async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let paths = HelperPaths(directory: directory)
    settings = SettingsStore(paths: paths)
    ledger = SpendingLedger(paths: paths)
    try await settings.update {
      $0.phone = Self.phone
      if sharesProject, let waiting { $0.projects = [waiting.workingDirectory] }
    }
    sessions = ScriptedSessions(summaries: waiting.map { [$0] } ?? [])

    var timings = CallCoordinator.Timings()
    timings.ring = ring
    timings.farewell = .milliseconds(10)
    (timings.followUp, timings.followUpPoll) = (followUp, .milliseconds(10))
    coordinator = CallCoordinator(
      link: link,
      settings: settings,
      sessions: sessions,
      consultant: ScriptedConsultant(),
      push: push,
      voice: voice,
      carriedVoice: voice,
      ledger: ledger,
      timings: timings,
      macName: "Test Mac"
    )
    fromHelper = await link.connect().outgoing
  }

  /// The next message the helper sends the phone.
  func nextMessage() async -> HelperMessage? {
    await fromHelper.first { _ in true }
  }

  /// The messages the helper sends the phone, up to and including `last`.
  func messages(through last: HelperMessage) async -> [HelperMessage] {
    var messages: [HelperMessage] = []
    while let message = await nextMessage() {
      messages.append(message)
      if message == last { break }
    }
    return messages
  }

  func phoneSends(_ messages: PhoneMessage...) async {
    for message in messages {
      await coordinator.handle(message)
    }
  }

  /// Starts a call from the unlocked phone and connects its voice session.
  func connectedCall() async throws -> (id: CallID, voice: ScriptedVoiceSession) {
    let call = CallID()
    await phoneSends(.unlocked(true), .callRequested(call), .offered(call, sdp: "offer"))
    _ = await messages(through: .connected(call, sdp: "answer to offer"))
    return (call, try #require(await voice.sessions.first))
  }
}

/// Answers every question the same way.
struct ScriptedConsultant: SessionConsulting {
  func ask(_ question: String, of _: SessionSummary) -> String {
    "The agent says: \(question)"
  }
}

/// A fixed set of sessions that records the instructions sent to them.
actor ScriptedSessions: SessionAnswering {
  private(set) var summaries: [SessionSummary]

  private(set) var requests: [ReplyRequest] = []

  private var onReply: @Sendable () async -> Void = {}

  private var delivery = Delivery.started

  init(summaries: [SessionSummary]) {
    self.summaries = summaries
  }

  func set(_ summaries: [SessionSummary]) {
    self.summaries = summaries
  }

  /// Has every instruction from now on turned down.
  func refuseReplies() {
    delivery = .refused(.sessionIsWorking, detail: nil)
  }

  /// Has every instruction from now on dropped by the agent, for the reason given.
  func dropReplies(because reason: String) {
    delivery = .refused(.agentRefused, detail: reason)
  }

  /// Has something happen while an instruction is on its way to a session.
  func whileReplying(_ action: @escaping @Sendable () async -> Void) {
    onReply = action
  }

  func history(of _: SessionKey, within _: String) -> [SessionHistory.Exchange] {
    [.init(prompt: "Add a sessions table.", answer: summaries.first?.finishedTurn?.answer)]
  }

  func hasWorkedOnly(within _: String, session _: SessionKey) -> Bool {
    true
  }

  func reply(to request: ReplyRequest) async -> ReplyResult {
    requests.append(request)
    await onReply()
    return ReplyResult(session: request.session, delivery: delivery)
  }
}

actor RecordingPushSender: PushSending {
  private(set) var announcements: [CallAnnouncement] = []
  private(set) var rung: [Handset] = []

  func ring(_ announcement: CallAnnouncement, phone _: PhoneRegistration, handset: Handset) throws {
    if handset == .phone { announcements.append(announcement) }
    rung.append(handset)
  }
}

/// Answers every offer with a session the test drives.
actor ScriptedVoiceService: VoiceService, VoiceCarrying {
  private(set) var offers: [String] = []
  private(set) var briefings: [VoiceBriefing] = []
  private(set) var sessions: [ScriptedVoiceSession] = []

  func startSession(offer: String, briefing: VoiceBriefing) throws -> any VoiceSession {
    let session = ScriptedVoiceSession(answer: "answer to \(offer)")
    offers.append(offer)
    briefings.append(briefing)
    sessions.append(session)
    return session
  }

  func startCarriedSession(briefing: VoiceBriefing) throws -> any CarriedVoiceSession {
    let session = ScriptedVoiceSession(answer: "")
    briefings.append(briefing)
    sessions.append(session)
    return session
  }
}

actor ScriptedVoiceSession: CarriedVoiceSession {
  nonisolated let sdpAnswer: String
  nonisolated let events: AsyncStream<VoiceEvent>
  nonisolated let speech: AsyncStream<Data>

  /// The caller's audio the session was sent, as it is sent.
  nonisolated let heard: AsyncStream<Data>

  /// The results returned for tool calls, by call.
  private(set) var results: [String: String] = [:]

  /// What the voice was told to read word for word.
  private(set) var readAloud: [String] = []

  /// What the voice was told to act on.
  private(set) var instructions: [String] = []

  /// What the voice is told to act on, as it is told.
  nonisolated let instructed: AsyncStream<String>

  nonisolated private let told: AsyncStream<String>.Continuation
  nonisolated private let script: AsyncStream<VoiceEvent>.Continuation
  nonisolated private let speaking: AsyncStream<Data>.Continuation
  nonisolated private let hearing: AsyncStream<Data>.Continuation
  private var awaited: [String: CheckedContinuation<String, Never>] = [:]

  init(answer: String) {
    sdpAnswer = answer
    (events, script) = AsyncStream.makeStream()
    (instructed, told) = AsyncStream.makeStream()
    (speech, speaking) = AsyncStream.makeStream()
    (heard, hearing) = AsyncStream.makeStream()
  }

  nonisolated func hear(_ audio: Data) {
    hearing.yield(audio)
  }

  /// Has the voice say a stretch of mono 16-bit PCM at 24 kHz.
  nonisolated func speak(_ samples: Data) {
    speaking.yield(samples)
  }

  func resolve(_ request: ToolRequest, with output: String) {
    results[request.id] = output
    awaited.removeValue(forKey: request.id)?.resume(returning: output)
  }

  /// Has the model call a tool, and waits for the result it gets back.
  func call(_ tool: ConversationTool, _ arguments: String = "{}") async -> String {
    let id = UUID().uuidString
    emit(.toolRequested(ToolRequest(id: id, name: tool.rawValue, arguments: arguments)))
    if let result = results[id] { return result }
    return await withCheckedContinuation { awaited[id] = $0 }
  }

  func say(exactly text: String) {
    readAloud.append(text)
  }

  func instruct(_ instruction: String) {
    instructions.append(instruction)
    told.yield(instruction)
  }

  nonisolated func emit(_ event: VoiceEvent) {
    script.yield(event)
  }

  func close() {
    script.finish()
  }
}
