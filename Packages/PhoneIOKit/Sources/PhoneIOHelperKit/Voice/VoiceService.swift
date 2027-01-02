public import Foundation

/// What the voice agent is told before a call starts.
public struct VoiceBriefing: Sendable, Equatable {
  /// How the agent behaves for the whole call.
  public let instructions: String

  /// What the agent says first, before the person speaks.
  public let opening: String

  /// How the model behind the voice looks things up and drafts instructions.
  public let backend: BackendBriefing

  public init(instructions: String, opening: String, backend: BackendBriefing) {
    self.instructions = instructions
    self.opening = opening
    self.backend = backend
  }
}

/// What the model behind the voice is told, and what it may call.
public struct BackendBriefing: Sendable, Equatable {
  public let instructions: String
  public let tools: [VoiceTool]

  public init(instructions: String, tools: [VoiceTool]) {
    self.instructions = instructions
    self.tools = tools
  }
}

/// A function the model behind the voice may call; the helper carries it out.
public struct VoiceTool: Sendable, Equatable {
  public let name: String
  public let description: String
  public let parameters: [Parameter]

  public init(name: String, description: String, parameters: [Parameter] = []) {
    self.name = name
    self.description = description
    self.parameters = parameters
  }

  public struct Parameter: Sendable, Equatable {
    public let name: String
    public let description: String
    public let kind: Kind
    public let isRequired: Bool

    public init(
      _ name: String,
      _ description: String,
      kind: Kind = .string,
      isRequired: Bool = true
    ) {
      self.name = name
      self.kind = kind
      self.isRequired = isRequired
      self.description = description
    }

    public enum Kind: String, Sendable {
      case string
      case integer
    }
  }
}

/// A call the model behind the voice made to one of its tools.
public struct ToolRequest: Sendable, Equatable {
  /// Identifies the call when its result is returned.
  public let id: String

  public let name: String

  /// The arguments, as a JSON object.
  public let arguments: String

  public init(id: String, name: String, arguments: String) {
    self.id = id
    self.name = name
    self.arguments = arguments
  }
}

/// Something that happened in a voice session.
public enum VoiceEvent: Sendable, Equatable {
  /// A fragment of what the person said.
  case heard(String)

  /// A fragment of what the agent said.
  case said(String)

  /// The model behind the voice called a tool and awaits its result.
  case toolRequested(ToolRequest)

  /// The session is over, with the reason the service gave and the seconds it billed.
  case closed(reason: String, billedSeconds: Int?)

  /// The model behind the voice started on a piece of work, or finished it.
  case working(Bool)

  /// The seconds of voice the service has billed so far.
  case billed(seconds: Int)

  /// The model behind the voice finished a piece of work, using this many tokens.
  case thought(BackendUsage)

  /// The service reported an error and the session went on.
  case failed(String)
}

/// The tokens one piece of delegated work used.
public struct BackendUsage: Codable, Sendable, Equatable {
  public var inputTokens = 0

  /// The part of ``inputTokens`` the service read from its cache, at a lower price.
  public var cachedInputTokens = 0
  public var outputTokens = 0

  public init() {}

  static func += (lhs: inout Self, rhs: Self) {
    lhs.inputTokens += rhs.inputTokens
    lhs.cachedInputTokens += rhs.cachedInputTokens
    lhs.outputTokens += rhs.outputTokens
  }
}

/// A running voice conversation whose audio flows between the phone and the voice service.
public protocol VoiceSession: Sendable {
  /// The WebRTC answer to the phone's offer.
  var sdpAnswer: String { get }

  /// What happens in the session, until it closes.
  var events: AsyncStream<VoiceEvent> { get }

  /// Returns a tool's result to the model that called it.
  func resolve(_ request: ToolRequest, with output: String) async

  /// Has the voice say something word for word.
  func say(exactly text: String) async

  /// Tells the voice something it should act on, such as news to pass on to the person.
  func instruct(_ instruction: String) async

  /// Ends the conversation and waits briefly for the service to confirm.
  func close() async
}

/// A voice conversation whose audio the helper carries itself: to and from a handset that has no
/// WebRTC, or for a rehearsal, where the helper speaks in the person's place.
public protocol CarriedVoiceSession: VoiceSession {
  /// What the voice says, in stretches of mono 16-bit PCM at 24 kHz. The oldest of what nobody
  /// takes is dropped.
  var speech: AsyncStream<Data> { get }

  /// Sends the next stretch of the caller's audio: mono 16-bit PCM at 24 kHz.
  func hear(_ audio: Data) async
}

/// Starts voice conversations whose audio the helper carries.
public protocol VoiceCarrying: Sendable {
  func startCarriedSession(briefing: VoiceBriefing) async throws -> any CarriedVoiceSession
}

/// Starts voice conversations.
public protocol VoiceService: Sendable {
  /// - Parameters:
  ///   - offer: The phone's WebRTC offer.
  ///   - briefing: What the voice is told as the conversation starts.
  func startSession(offer: String, briefing: VoiceBriefing) async throws -> any VoiceSession
}

/// Why a voice session could not start.
public enum VoiceError: LocalizedError, Equatable {
  case noKey
  case rejected(status: Int, message: String)

  public var errorDescription: String? {
    String(localized: "Couldn’t start the voice session.", bundle: .module)
  }

  public var failureReason: String? {
    switch self {
      case .noKey:
        String(localized: "No OpenAI API key has been imported.", bundle: .module)
      case let .rejected(status, message):
        String(
          localized:
            "OpenAI answered with HTTP status \(status, format: .number.grouping(.never)): \(message)",
          bundle: .module
        )
    }
  }

  public var recoverySuggestion: String? {
    switch self {
      case .noKey: String(localized: "Run “phoneio keys openai”.", bundle: .module)
      case .rejected: nil
    }
  }
}
