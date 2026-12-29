import Foundation

/// The Markdown coding agents write, made ready to show.
enum AgentMarkdown {
  /// The whole message, with emphasis and code styled and its line breaks kept. Links show as
  /// plain text, because the agent may only be repeating one it read.
  static func styled(_ message: String) -> AttributedString {
    let options = AttributedString.MarkdownParsingOptions(
      interpretedSyntax: .inlineOnlyPreservingWhitespace
    )
    guard var text = try? AttributedString(markdown: message, options: options) else {
      return AttributedString(message)
    }
    text.link = nil
    return text
  }

  /// The last paragraph, which is where an agent usually puts its question.
  static func closingWords(of message: String) -> AttributedString {
    let paragraphs = message.split(separator: "\n\n")
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    return styled(paragraphs.last { !$0.isEmpty } ?? message)
  }
}
