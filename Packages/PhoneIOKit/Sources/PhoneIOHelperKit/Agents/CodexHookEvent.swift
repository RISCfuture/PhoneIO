import Foundation
import PhoneIOCore

/// The JSON Codex writes to a command hook's standard input.
struct CodexHookEvent: Decodable, Sendable {
  /// The sources of a session that starts with no conversation behind it.
  private static let freshSources: Set = ["startup", "clear"]

  /// The hook's event name, such as `Stop`; Codex may send names this build does not know.
  let name: String

  let sessionID: String
  let turnID: String?
  let workingDirectory: String?
  let lastAssistantMessage: String?
  let prompt: String?

  /// How a session that starts came about, such as `startup` or `resume`.
  let source: String?

  var key: SessionKey { .init(product: .codex, id: sessionID) }

  /// The session events this hook amounts to, in order.
  func sessionEvents(at date: Date) -> [SessionEvent] {
    switch name {
      case "SessionStart":
        [.started(isFresh: Self.freshSources.contains(source ?? ""))]
      case "UserPromptSubmit":
        [.prompted(isFromPerson: true, text: prompt), .becameBusy]
      case "Stop":
        stopEvents(at: date)
      case "Interrupt":
        [.becameQuiet]
      case "SessionEnd":
        [.ended]
      default:
        []
    }
  }

  private func stopEvents(at date: Date) -> [SessionEvent] {
    guard let turnID else { return [.becameQuiet] }
    let turn = FinishedTurn(id: turnID, answer: lastAssistantMessage ?? "", endedAt: date)
    return [.turnFinished(turn), .becameQuiet]
  }

  enum CodingKeys: String, CodingKey {
    case name = "hook_event_name"
    case sessionID = "session_id"
    case turnID = "turn_id"
    case workingDirectory = "cwd"
    case lastAssistantMessage = "last_assistant_message"
    case prompt
    case source
  }
}
