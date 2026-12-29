import PhoneIOCore

extension PendingAsk {
  /// The asking as a turn awaiting an answer, so that whatever waits on turns waits on it too.
  var asTurn: FinishedTurn {
    .init(id: id, answer: narration, endedAt: askedAt)
  }

  /// The questions and their choices in words, for a model to work from.
  var narration: String {
    """
    The agent has paused to ask the developer a multiple-choice question and waits for the answer.
    \(questions.enumerated().map { $1.narration(number: $0 + 1) }.joined(separator: "\n"))
    The developer may also answer any question in their own words.
    """
  }
}

extension PendingAsk.Question {
  fileprivate func narration(number: Int) -> String {
    let choices = options.map(\.narration).joined(separator: "\n")
    let rule = allowsSeveral ? "choose one or more" : "choose one"
    return "Question \(number), “\(header)”: \(question) (\(rule))\n\(choices)"
  }
}

extension PendingAsk.Option {
  fileprivate var narration: String {
    explanation.map { "  - \(label): \($0)" } ?? "  - \(label)"
  }
}
