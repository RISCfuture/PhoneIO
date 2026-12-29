public import PhoneIOCore

/// What a finished turn leaves the person to do.
public enum TurnNeed: String, Sendable, CaseIterable {
  /// The agent asked something and waits for the answer.
  case question

  /// The agent cannot go on without the person: a failure, a missing permission, a decision.
  case blocked

  /// The work is finished and nothing is asked.
  case done

  /// The agent said it would keep going, so the pause is not for the person.
  case stillWorking
}

extension TurnNeed: Codable {}

/// Judges what a finished turn leaves the person to do.
public protocol TurnClassifying: Sendable {
  /// - Parameters:
  ///   - turn: The finished turn to judge.
  ///   - folder: The directory the turn's session runs in.
  func need(after turn: FinishedTurn, in folder: String) async -> TurnNeed
}

/// Judges a turn by its closing words alone, without sending them anywhere.
public struct ClosingWordsClassifier: TurnClassifying {
  private static let closingLength = 600

  private static let blockers = [
    "i need", "i can’t", "i can't", "cannot proceed", "unable to", "blocked", "permission",
    "let me know", "please confirm", "which would you", "would you like", "should i", "do you want"
  ]

  public init() {}

  public func need(after turn: FinishedTurn, in _: String) -> TurnNeed {
    let closing = turn.answer.suffix(Self.closingLength).lowercased()
    if closing.contains("?") { return .question }
    return Self.blockers.contains(where: closing.contains) ? .blocked : .done
  }
}
