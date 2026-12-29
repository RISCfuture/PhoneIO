import Foundation

/// The body of `POST /v1/live/sessions`.
struct LiveSessionRequest: Encodable {
  let session: Session
  let transport: Transport

  init(offer: String, briefing: VoiceBriefing, configuration: VoiceConfiguration) {
    session = Session(briefing: briefing, configuration: configuration, format: nil)
    transport = Transport(sdp: offer)
  }

  struct Session: Encodable {
    let model: String
    let instructions: String
    let input: [Message]
    let audio: Audio
    let delegation: Delegation

    /// - Parameter format: The audio format of a session carried on a WebSocket; `nil` for
    ///   WebRTC, which negotiates its own.
    init(briefing: VoiceBriefing, configuration: VoiceConfiguration, format: Audio.Format?) {
      model = configuration.liveModel
      instructions = briefing.instructions
      input = [.init(role: "developer", text: briefing.opening)]
      audio = .init(format: format, output: .init(voice: configuration.voice))
      delegation = .init(
        responses: .init(
          model: configuration.backendModel,
          instructions: briefing.backend.instructions,
          tools: briefing.backend.tools.map(Function.init)
        )
      )
    }
  }

  struct Delegation: Encodable {
    let type = "responses"
    let responses: Responses

    struct Responses: Encodable {
      let model: String
      let instructions: String
      let tools: [Function]
      let toolChoice = "auto"

      enum CodingKeys: String, CodingKey {
        case model
        case instructions
        case tools
        case toolChoice = "tool_choice"
      }
    }
  }

  /// A function tool in strict mode, where every parameter is listed as required and an optional
  /// one may be null.
  struct Function: Encodable {
    let type = "function"
    let name: String
    let description: String
    let parameters: Schema
    let strict = true

    init(_ tool: VoiceTool) {
      name = tool.name
      description = tool.description
      parameters = Schema(
        properties: Dictionary(
          uniqueKeysWithValues: tool.parameters.map { ($0.name, Schema.Property($0)) }
        ),
        required: tool.parameters.map(\.name)
      )
    }

    struct Schema: Encodable {
      let type = "object"
      let properties: [String: Property]
      let required: [String]
      let additionalProperties = false

      struct Property: Encodable {
        let type: [String]
        let description: String

        init(_ parameter: VoiceTool.Parameter) {
          type =
            parameter.isRequired ? [parameter.kind.rawValue] : [parameter.kind.rawValue, "null"]
          description = parameter.description
        }
      }
    }
  }

  struct Message: Encodable {
    let type = "message"
    let role: String
    let content: [Content]

    init(role: String, text: String) {
      self.role = role
      content = [Content(text: text)]
    }
  }

  struct Content: Encodable {
    let type = "input_text"
    let text: String
  }

  struct Audio: Encodable {
    let format: Format?
    let output: Output

    struct Output: Encodable {
      let voice: String
    }

    /// Raw mono 16-bit little-endian PCM.
    struct Format: Encodable {
      static let rehearsal = Self(rate: 24_000)

      let type = "audio/pcm"
      let rate: Int
    }
  }

  struct Transport: Encodable {
    let type = "webrtc"
    let sdp: String
  }
}

/// The body of a successful `POST /v1/live/sessions`.
struct LiveSessionResponse: Decodable {
  let session: Session
  let transport: Transport

  struct Session: Decodable {
    let id: String
  }

  struct Transport: Decodable {
    let sdp: String
  }
}

/// The body of a refused request.
struct LiveErrorResponse: Decodable {
  let error: LiveError
}

struct LiveError: Decodable {
  let message: String
}

/// An event from a live session, reduced to the fields the helper reads.
struct LiveEvent: Decodable {
  let type: String
  let delta: String?
  let reason: String?
  let usage: Usage?
  let error: LiveError?

  /// The delegation a nested Responses event belongs to.
  let delegation: String?

  /// The Responses event a `response.event` envelope carries.
  let nested: Nested?

  /// What the event means to a call; `nil` for events the helper ignores.
  var voiceEvent: VoiceEvent? {
    switch type {
      case "session.input_transcript.delta": delta.map(VoiceEvent.heard)
      case "session.output_transcript.delta": delta.map(VoiceEvent.said)
      case "session.closed": .closed(reason: reason ?? "", billedSeconds: usage?.wholeSeconds)
      case "session.usage.updated": usage?.wholeSeconds.map(VoiceEvent.billed)
      case "error": .failed(error?.message ?? "")
      default:
        nested?.toolRequest.map(VoiceEvent.toolRequested) ?? nested?.usage.map(VoiceEvent.thought)
    }
  }

  enum CodingKeys: String, CodingKey {
    case type
    case delta
    case reason
    case usage
    case error
    case delegation = "delegation_id"
    case nested = "event"
  }

  struct Usage: Decodable {
    let seconds: Double?

    var wholeSeconds: Int? { seconds.map { Int($0.rounded(.up)) } }
  }

  struct Nested: Decodable {
    let type: String
    let item: Item?
    let response: Response?

    /// The tokens a finished piece of delegated work used.
    var usage: BackendUsage? {
      guard type == "response.completed", let tokens = response?.usage else { return nil }
      var usage = BackendUsage()
      usage.inputTokens = tokens.input ?? 0
      usage.cachedInputTokens = tokens.inputDetails?.cached ?? 0
      usage.outputTokens = tokens.output ?? 0
      return usage
    }

    /// The tool call a finished output item carries.
    var toolRequest: ToolRequest? {
      guard
        type == "response.output_item.done", let item, item.type == "function_call",
        let id = item.callID, let name = item.name
      else { return nil }
      return ToolRequest(id: id, name: name, arguments: item.arguments ?? "{}")
    }
  }

  struct Response: Decodable {
    let usage: Tokens?
  }

  struct Tokens: Decodable {
    let input: Int?
    let output: Int?
    let inputDetails: Details?

    enum CodingKeys: String, CodingKey {
      case input = "input_tokens"
      case output = "output_tokens"
      case inputDetails = "input_tokens_details"
    }

    struct Details: Decodable {
      let cached: Int?

      enum CodingKeys: String, CodingKey {
        case cached = "cached_tokens"
      }
    }
  }

  struct Item: Decodable {
    let type: String
    let callID: String?
    let name: String?
    let arguments: String?

    enum CodingKeys: String, CodingKey {
      case type
      case callID = "call_id"
      case name
      case arguments
    }
  }
}

/// A command the helper sends on a session's sideband.
enum LiveCommand: Encodable {
  /// Starts a session on a WebSocket of its own.
  case start(LiveSessionRequest.Session)

  /// Carries the caller's audio on such a WebSocket.
  case audio(Data)

  case close

  /// Returns a function's result to the delegated work.
  case toolResult(call: String, output: String)

  /// Resumes delegated work once its tool results are in.
  case continueWork

  /// Adds an instruction for the voice, for the whole session.
  case instruct(String)

  var isAudio: Bool {
    if case .audio = self { true } else { false }
  }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    switch self {
      case .start(let session):
        try container.encode("session.start", forKey: .type)
        try container.encode(session, forKey: .session)
      case .audio(let samples):
        try container.encode("session.input_audio.append", forKey: .type)
        try container.encode(samples.base64EncodedString(), forKey: .audio)
      case .close:
        try container.encode("session.close", forKey: .type)
      case let .toolResult(call, output):
        try container.encode("response.item.create", forKey: .type)
        try container.encode(ToolResult(callID: call, output: output), forKey: .item)
      case .continueWork:
        try container.encode("response.create", forKey: .type)
      case .instruct(let content):
        try container.encode("session.instructions.append", forKey: .type)
        try container.encode(content, forKey: .content)
        try container.encodeNil(forKey: .delegation)
    }
  }

  private enum CodingKeys: String, CodingKey {
    case type
    case session
    case audio
    case item
    case content
    case delegation = "delegation_id"
  }

  private struct ToolResult: Encodable {
    let type = "function_call_output"
    let callID: String
    let output: String

    enum CodingKeys: String, CodingKey {
      case type
      case callID = "call_id"
      case output
    }
  }
}
