import Foundation
public import PhoneIOCore

extension SessionSummary {
  /// What the session waits for, in a line: the question it is paused on, or else the paragraph of
  /// its answer that asks something, or the last one.
  public var waitingFor: String? {
    if let question = ask?.questions.first { return question.question }
    let paragraphs = finishedTurn?.answer.paragraphs ?? []
    return paragraphs.last { $0.contains("?") } ?? paragraphs.last
  }
}

extension FinishedTurn {
  /// What of the answer counts toward the risk of `reply`, for a reply that rests on it: the
  /// paragraph that asks something, with the choices listed after it. What comes before it counts
  /// too where the asking leans on it: the choices listed there when the reply points at one, and
  /// the paragraph there when the question points back at it. When nothing is asked, a reply that
  /// rests wholly on the answer is judged with all of it.
  func question(answeredBy reply: String) -> String? {
    guard let deference = Deference(of: reply) else { return nil }
    let paragraphs = answer.paragraphs
    guard let asking = paragraphs.lastIndex(where: { $0.contains("?") }) else {
      return deference == .whole ? paragraphs.joined(separator: "\n") : nil
    }
    let choicesAfter = paragraphs[(asking + 1)...].prefix(while: \.isListed)
    let earlier = paragraphs[..<asking]
    let choicesBefore =
      Deference.pointsAtChoice(reply) ? earlier.reversed().prefix(while: \.isListed).reversed() : []
    let proposal = Deference.pointsBack(paragraphs[asking]) ? earlier.suffix(1) : []
    let leadIn = choicesBefore.isEmpty ? Array(proposal) : choicesBefore
    return (leadIn + [paragraphs[asking]] + choicesAfter).joined(separator: "\n")
  }
}

extension String {
  /// Whether the paragraph is an item, or several, of a list.
  fileprivate var isListed: Bool { starts(with: /(?:\d+[.)]|[-*•])\s/) }

  /// The text's paragraphs, each on one line and without Markdown's marks.
  fileprivate var paragraphs: [String] {
    split(separator: /\n\s*\n/)
      .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ").withoutMarkdown }
      .filter { !$0.isEmpty }
  }

  private var withoutMarkdown: String {
    let options = AttributedString.MarkdownParsingOptions(
      interpretedSyntax: .inlineOnlyPreservingWhitespace
    )
    guard let text = try? AttributedString(markdown: self, options: options) else { return self }
    return String(text.characters)
  }
}
