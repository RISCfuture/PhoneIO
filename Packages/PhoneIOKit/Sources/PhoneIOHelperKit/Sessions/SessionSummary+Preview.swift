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

extension String {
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
