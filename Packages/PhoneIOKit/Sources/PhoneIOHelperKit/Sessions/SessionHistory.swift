import PhoneIOCore

/// The most recent exchanges of a session: what it was asked and what it answered.
struct SessionHistory: Sendable, Equatable {
  private static let limit = 12

  private(set) var exchanges: [Exchange] = []

  mutating func record(_ event: SessionEvent) {
    switch event {
      case .prompted(_, let text):
        exchanges.append(Exchange(prompt: text, answer: nil))
      case .turnFinished(let turn):
        answerLastExchange(with: turn.answer)
      case .started, .becameBusy, .becameQuiet, .asked, .askSettled, .stopped, .ended:
        return
    }
    exchanges = exchanges.suffix(Self.limit)
  }

  private mutating func answerLastExchange(with answer: String) {
    if let last = exchanges.indices.last, exchanges[last].answer == nil {
      exchanges[last].answer = answer
    } else {
      exchanges.append(Exchange(prompt: nil, answer: answer))
    }
  }

  /// One prompt and the answer it got; either may be unknown.
  struct Exchange: Sendable, Equatable {
    var prompt: String?
    var answer: String?
  }
}
