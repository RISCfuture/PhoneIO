import Foundation
import os

/// Starts GPT-Live sessions: for the phone's WebRTC offers, following each over a sideband socket,
/// and on a socket of their own that carries the audio too.
struct OpenAILiveVoice: VoiceService {
  private static let sessions = "https://api.openai.com/v1/live/sessions"
  private static let sockets = "wss://api.openai.com/v1/live/sessions"
  private static let timeout: TimeInterval = 30
  private static let log = Logger(subsystem: "codes.tim.PhoneIO.Helper", category: "voice")

  private let settings: SettingsStore
  private let secrets: any SecretStore

  init(settings: SettingsStore, secrets: any SecretStore) {
    self.settings = settings
    self.secrets = secrets
  }

  private static func authorized(_ url: String, key: String) throws -> URLRequest {
    guard let url = URL(string: url) else { throw VoiceError.rejected(status: 0, message: url) }
    var request = URLRequest(url: url, timeoutInterval: timeout)
    request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
    return request
  }

  func startSession(offer: String, briefing: VoiceBriefing) async throws -> any VoiceSession {
    let key = try key()
    let body = LiveSessionRequest(
      offer: offer,
      briefing: briefing,
      configuration: await settings.settings.voice
    )
    let created = try await create(body, key: key)
    let attachment = try Self.authorized(
      "\(Self.sockets)/\(created.session.id)/attach",
      key: key
    )
    let session = OpenAILiveSession(answer: created.transport.sdp, opening: nil) {
      URLSession.shared.webSocketTask(with: attachment)
    }
    await session.follow()
    return session
  }

  private func key() throws -> String {
    guard let key = try secrets.read(.openAIKey) else { throw VoiceError.noKey }
    return key
  }

  /// Asks OpenAI for a session, once more if the first request never got an answer.
  private func create(_ body: LiveSessionRequest, key: String) async throws -> LiveSessionResponse {
    var request = try Self.authorized(Self.sessions, key: key)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONEncoder().encode(body)

    let (data, response) = try await answer(to: request)
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard (200..<300).contains(status) else {
      let refusal = try? JSONDecoder().decode(LiveErrorResponse.self, from: data)
      throw VoiceError.rejected(status: status, message: refusal?.error.message ?? "")
    }
    return try JSONDecoder().decode(LiveSessionResponse.self, from: data)
  }

  private func answer(to request: URLRequest) async throws -> (Data, URLResponse) {
    do {
      return try await URLSession.shared.data(for: request)
    } catch let error as URLError {
      Self.log.error("Asking again for a session: \(error.localizedDescription, privacy: .public)")
      return try await URLSession.shared.data(for: request)
    }
  }
}

extension OpenAILiveVoice: VoiceCarrying {
  func startCarriedSession(briefing: VoiceBriefing) async throws -> any CarriedVoiceSession {
    let connection = try Self.authorized(Self.sockets, key: try key())
    let start = LiveCommand.start(
      .init(briefing: briefing, configuration: await settings.settings.voice, format: .carried)
    )
    let session = OpenAILiveSession(answer: "", opening: start) {
      URLSession.shared.webSocketTask(with: connection)
    }
    await session.follow()
    return session
  }
}

/// The part of a sideband message that says what kind it is.
private struct EventHeader: Decodable {
  let type: String
}

/// A GPT-Live session followed, and steered, through a socket: the sideband of a phone's session,
/// or the one connection of a session whose audio the helper carries.
private actor OpenAILiveSession: CarriedVoiceSession {
  /// How many stretches of speech wait for a listener before the oldest are dropped.
  private static let speechBacklog = 1_024

  private static let closeGrace: Duration = .seconds(20)

  /// The waits before each further attempt to attach a sideband that OpenAI was not ready for.
  private static let attachmentRetries: [Duration] = [
    .milliseconds(250), .milliseconds(500), .seconds(1), .seconds(2)
  ]
  private static let log = Logger(subsystem: "codes.tim.PhoneIO.Helper", category: "voice")

  /// Whether every message but the audio is written to the log, for working on the helper. A
  /// release build never does, since the messages hold what was said.
  private static let tracesMessages: Bool = {
    #if DEBUG
      ProcessInfo.processInfo.environment["PHONEIO_TRACE_VOICE"] != nil
    #else
      false
    #endif
  }()
  private static let traceLength = 600
  private static let delegationCreated = "session.delegation.created"
  private static let outputAudio = "session.output_audio.delta"
  private static let audioEvents = ["session.input_audio.append", outputAudio]

  nonisolated let sdpAnswer: String
  nonisolated let events: AsyncStream<VoiceEvent>
  nonisolated let speech: AsyncStream<Data>

  private let attach: @Sendable () -> URLSessionWebSocketTask

  /// What each newly opened socket is sent first.
  private let opening: LiveCommand?
  private let continuation: AsyncStream<VoiceEvent>.Continuation
  private let speaking: AsyncStream<Data>.Continuation
  private var sideband: URLSessionWebSocketTask
  private var hasHeardFromSession = false
  private var ledger = DelegationLedger()
  private var reading: Task<Void, Never>?

  init(
    answer: String,
    opening: LiveCommand?,
    attach: @escaping @Sendable () -> URLSessionWebSocketTask
  ) {
    sdpAnswer = answer
    self.opening = opening
    self.attach = attach
    sideband = attach()
    (events, continuation) = AsyncStream.makeStream()
    (speech, speaking) = AsyncStream.makeStream(
      bufferingPolicy: .bufferingNewest(Self.speechBacklog)
    )
    sideband.resume()
  }

  /// Reads the sideband until the session closes or the socket drops.
  func follow() async {
    if let opening { await send(opening) }
    reading = Task {
      await readUntilClosed()
      continuation.finish()
      speaking.finish()
      sideband.cancel(with: .normalClosure, reason: nil)
    }
  }

  /// Reads until the session closes, attaching again while OpenAI has yet to accept the sideband.
  private func readUntilClosed() async {
    var retries = Self.attachmentRetries[...]
    while true {
      do {
        try await readMessages()
        return
      } catch {
        Self.log.error("The sideband dropped: \(String(describing: error), privacy: .public)")
        guard !hasHeardFromSession, let wait = retries.popFirst() else { return }
        try? await Task.sleep(for: wait)
        sideband = attach()
        sideband.resume()
        if let opening { await send(opening) }
      }
    }
  }

  private func readMessages() async throws {
    var isClosed = false
    while !isClosed {
      let message = try await sideband.receive()
      hasHeardFromSession = true
      guard case .string(let text) = message else { continue }
      isClosed = await receive(text)
    }
  }

  func resolve(_ request: ToolRequest, with output: String) async {
    await send(.toolResult(call: request.id, output: output))
    if ledger.resolved(request.id) { await send(.continueWork) }
  }

  func hear(_ audio: Data) async {
    await send(.audio(audio))
  }

  func say(exactly text: String) async {
    await send(
      .instruct(
        "Read the following exactly, without an introduction or explanation: <say>\(text)</say>"
      )
    )
  }

  func instruct(_ instruction: String) async {
    await send(.instruct(instruction))
  }

  func close() async {
    await send(.close)
    let timeout = Task { [sideband] in
      try? await Task.sleep(for: Self.closeGrace)
      if !Task.isCancelled { sideband.cancel(with: .goingAway, reason: nil) }
    }
    await reading?.value
    timeout.cancel()
  }

  /// Takes in one sideband message.
  ///
  /// - Returns: Whether the session has closed.
  private func receive(_ text: String) async -> Bool {
    guard let event = try? JSONDecoder().decode(LiveEvent.self, from: Data(text.utf8)) else {
      reportUnreadable(text)
      return false
    }
    note(event, from: text)
    if let samples = carriedSpeech(in: event) { speaking.yield(samples) }
    if track(event) { await send(.continueWork) }
    guard let voiceEvent = event.voiceEvent else { return false }
    continuation.yield(voiceEvent)
    if case .closed = voiceEvent { return true }
    return false
  }

  /// The audio an event carries on a session's own socket. A sideband reflects the audio that a
  /// phone hears over WebRTC, which nobody needs.
  private func carriedSpeech(in event: LiveEvent) -> Data? {
    guard opening != nil, event.type == Self.outputAudio else { return nil }
    return event.delta.flatMap { Data(base64Encoded: $0) }
  }

  /// Logs a message that can't be decoded. It may hold what was said, so only its type and size
  /// are public.
  private func reportUnreadable(_ text: String) {
    let header = try? JSONDecoder().decode(EventHeader.self, from: Data(text.utf8))
    Self.log.error(
      """
      Unreadable \(header?.type ?? "untyped", privacy: .public) message of \
      \(text.utf8.count, privacy: .public) bytes: \
      \(text.prefix(Self.traceLength), privacy: .private)
      """
    )
  }

  /// Notes delegated work starting, asking for a tool, or finishing.
  ///
  /// - Returns: Whether the work should be asked to continue now.
  private func track(_ event: LiveEvent) -> Bool {
    if event.type == Self.delegationCreated { continuation.yield(.working(true)) }
    guard let delegation = event.delegation, let nested = event.nested else { return false }
    if let request = nested.toolRequest { ledger.requested(request.id, in: delegation) }
    switch nested.type {
      case "response.created":
        ledger.began(delegation)
      case "response.completed":
        if !ledger.hasCalls(in: delegation) { continuation.yield(.working(false)) }
        return ledger.completed(delegation)
      default:
        break
    }
    return false
  }

  private func note(_ event: LiveEvent, from text: String) {
    if let error = event.error {
      Self.log.error("The session reported an error: \(error.message, privacy: .public)")
    }
    if Self.tracesMessages, !Self.audioEvents.contains(event.type) {
      Self.log.info("Received \(text.prefix(Self.traceLength), privacy: .public)")
    }
  }

  private func send(_ command: LiveCommand) async {
    guard
      let data = try? JSONEncoder().encode(command),
      let text = String(bytes: data, encoding: .utf8)
    else { return }
    if Self.tracesMessages, !command.isAudio {
      Self.log.info("Sent \(text.prefix(Self.traceLength), privacy: .public)")
    }
    do {
      try await sideband.send(.string(text))
    } catch {
      Self.log.error("Could not send: \(String(describing: error), privacy: .public)")
    }
  }
}
