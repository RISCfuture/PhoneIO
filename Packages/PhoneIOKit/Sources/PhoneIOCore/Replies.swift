public import Foundation

/// Asks the helper to start a new turn in a session with `text` as the person's instruction.
public struct ReplyRequest: Codable, Sendable {
  /// The session to answer; `nil` means the only session that is waiting.
  public let session: SessionKey?

  /// The finished turn `text` answers. When set, the reply is refused unless the session still
  /// waits on that turn.
  public let turnID: String?

  public let text: String

  /// For a session paused on a multiple-choice question: one answer per question, in order.
  /// Without it, `text` answers a single question.
  public let answers: [String]?

  public init(
    session: SessionKey? = nil,
    turnID: String? = nil,
    text: String,
    answers: [String]? = nil
  ) {
    self.session = session
    self.turnID = turnID
    self.text = text
    self.answers = answers
  }
}

/// Why the helper did not start a turn.
public enum ReplyRefusal: String, Sendable, LocalizedError {
  case noWaitingSession
  case severalWaitingSessions
  case unknownSession
  case sessionIsWorking
  case sessionWasInterrupted
  case turnAlreadyAnswered
  case sessionUnreachable
  case agentRefused
  case needsAnswerPerQuestion

  public var errorDescription: String? {
    String(localized: "Couldn’t start a new turn.", bundle: .module)
  }

  public var failureReason: String? {
    switch self {
      case .noWaitingSession:
        String(localized: "No session is waiting for an answer.", bundle: .module)
      case .severalWaitingSessions:
        String(localized: "More than one session is waiting for an answer.", bundle: .module)
      case .unknownSession:
        String(localized: "The helper doesn’t know that session.", bundle: .module)
      case .sessionIsWorking:
        String(localized: "The session is still working.", bundle: .module)
      case .sessionWasInterrupted:
        String(
          localized: "The session was stopped and only accepts a prompt typed at its terminal.",
          bundle: .module
        )
      case .turnAlreadyAnswered:
        String(localized: "The session has moved on from that turn.", bundle: .module)
      case .sessionUnreachable:
        String(localized: "The session didn’t pick up the instruction.", bundle: .module)
      case .agentRefused:
        String(localized: "The agent refused the instruction.", bundle: .module)
      case .needsAnswerPerQuestion:
        String(
          localized: "The session is asking several questions and needs an answer to each.",
          bundle: .module
        )
    }
  }

  public var recoverySuggestion: String? {
    switch self {
      case .severalWaitingSessions:
        String(localized: "Name the session to answer.", bundle: .module)
      default: nil
    }
  }
}

extension ReplyRefusal: Codable {}

/// What became of an instruction handed to a session.
public enum Delivery: Codable, Sendable, Equatable {
  /// The session began a turn with the instruction.
  case started

  /// The agent accepted the instruction but has not been seen to start on it.
  case queued

  /// No turn was started. `detail` is the agent's own explanation, when it gave one.
  case refused(ReplyRefusal, detail: String?)
}

/// The helper's answer to a ``ReplyRequest``.
public struct ReplyResult: Codable, Sendable, Equatable {
  /// The session the reply went to, once one was chosen.
  public let session: SessionKey?

  public let delivery: Delivery

  public init(session: SessionKey?, delivery: Delivery) {
    self.session = session
    self.delivery = delivery
  }
}
