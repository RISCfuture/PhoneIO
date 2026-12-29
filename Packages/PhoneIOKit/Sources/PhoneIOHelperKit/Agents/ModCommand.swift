import Foundation

/// What the helper asks the Claude Code mod to do in its session.
struct ModCommand: Codable, Sendable, Equatable {
  static let wait = Self(kind: .wait)

  let kind: Kind
  let id: UUID?
  let text: String?

  /// The asking that `answers` settles.
  let ask: String?

  /// The answer to each question of the asking, by the question's text.
  let answers: [String: String]?

  private init(
    kind: Kind,
    id: UUID? = nil,
    text: String? = nil,
    ask: String? = nil,
    answers: [String: String]? = nil
  ) {
    self.kind = kind
    self.id = id
    self.text = text
    self.ask = ask
    self.answers = answers
  }

  static func submit(_ text: String, id: UUID = UUID()) -> Self {
    .init(kind: .submit, id: id, text: text)
  }

  static func answer(_ ask: String, with answers: [String: String], id: UUID = UUID()) -> Self {
    .init(kind: .answer, id: id, ask: ask, answers: answers)
  }

  enum Kind: String, Codable, Sendable {
    /// Submit `text` as the person's prompt.
    case submit

    /// Answer the multiple-choice question the session is paused on.
    case answer

    /// Nothing to do yet; ask again.
    case wait
  }
}

/// The helper's answer to the mod's request for its next command.
enum CommandPoll: Sendable, Equatable {
  case command(ModCommand)

  /// A newer command loop of the same session has taken over, so this one should end.
  case superseded
}

/// The mod's report of how a command went.
struct CommandOutcome: Codable, Sendable, Equatable {
  let isDelivered: Bool

  /// Why the session refused the prompt, when it did.
  let reason: String?
}
