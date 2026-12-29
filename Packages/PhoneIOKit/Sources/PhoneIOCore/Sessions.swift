public import Foundation

/// A coding agent whose sessions PhoneIO watches.
public enum AgentProduct: String, Codable, Sendable, CaseIterable {
  case claudeCode = "claude"
  case codex
}

/// Identifies one agent session on this Mac.
public struct SessionKey: Hashable, Codable, Sendable, LosslessStringConvertible {
  public let product: AgentProduct

  /// The product's own identifier: a Claude Code session id or a Codex thread id.
  public let id: String

  public var description: String { "\(product.rawValue):\(id)" }

  /// Whether the id is safe to hand to a command line: letters, digits, hyphens and underscores
  /// only, and not starting with a hyphen, so it can never be read as an option.
  public var hasPlainID: Bool {
    !id.isEmpty && !id.hasPrefix("-")
      && id.utf8.allSatisfy { ($0 as UInt8).isPlainIDCharacter }
  }

  public init(product: AgentProduct, id: String) {
    self.product = product
    self.id = id
  }

  /// Parses `claude:<id>` or `codex:<id>`.
  public init?(_ description: String) {
    let parts = description.split(separator: ":", maxSplits: 1).map(String.init)
    guard parts.count == 2, let product = AgentProduct(rawValue: parts[0]), !parts[1].isEmpty else {
      return nil
    }
    self.init(product: product, id: parts[1])
  }
}

/// What a session is doing, as far as starting a new turn in it is concerned.
public enum SessionStatus: String, Codable, Sendable {
  /// A turn or a background agent is running.
  case working

  /// A turn finished, or paused on a question, and nobody has answered it.
  case waiting

  /// Nothing is running and nothing awaits an answer.
  case idle

  /// The person stopped the session, which then refuses prompts it did not see them type.
  case interrupted
}

/// The end of a turn that nobody has answered yet.
public struct FinishedTurn: Codable, Sendable, Equatable {
  public let id: String

  /// The agent's final message of the turn.
  public let answer: String

  public let endedAt: Date

  public init(id: String, answer: String, endedAt: Date) {
    self.id = id
    self.answer = answer
    self.endedAt = endedAt
  }
}

/// A session as the helper reports it to the CLI, its own window and the phone.
public struct SessionSummary: Codable, Sendable, Identifiable, Equatable {
  public let key: SessionKey

  /// The directory the session runs in.
  public let workingDirectory: String

  public let status: SessionStatus

  /// The turn awaiting an answer; present exactly while `status` is `waiting`. While ``ask`` is
  /// set it stands for the question: its id is the ask's and its answer is the question in words.
  public let finishedTurn: FinishedTurn?

  /// The multiple-choice question the session is paused on, if it is.
  public let ask: PendingAsk?

  public var id: SessionKey { key }

  public init(
    key: SessionKey,
    workingDirectory: String,
    status: SessionStatus,
    finishedTurn: FinishedTurn?,
    ask: PendingAsk? = nil
  ) {
    self.key = key
    self.workingDirectory = workingDirectory
    self.status = status
    self.finishedTurn = finishedTurn
    self.ask = ask
  }
}

extension UInt8 {
  fileprivate var isPlainIDCharacter: Bool {
    switch self {
      case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
        UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "-"), UInt8(ascii: "_"):
        true
      default:
        false
    }
  }
}
