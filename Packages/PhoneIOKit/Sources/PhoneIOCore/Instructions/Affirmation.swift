/// Decides whether what a person said is a plain yes.
///
/// It errs toward no: only a short answer made up entirely of agreement counts, so a question, an
/// objection, or a yes with anything else added to it does not.
enum Affirmation {
  /// The most words a plain yes runs to, allowing for a person who says it more than once.
  private static let maximumLength = 12

  /// The phrases that each amount to a yes.
  private static let agreement = phrases([
    "yes", "yeah", "yep", "yup", "ok", "okay", "sure", "sure thing", "of course", "correct",
    "confirm", "confirmed", "affirmative", "absolutely", "definitely", "exactly", "perfect", "fine",
    "send", "send it", "send that", "send this", "send the instruction", "send the answer",
    "send it off", "send it over", "do it", "do that", "do so", "go", "go ahead", "go for it",
    "i agree", "i confirm", "i do", "let’s do it", "let’s go",
    "that’s right", "that’s correct", "that’s good", "that’s great", "that’s fine",
    "that’s perfect", "that is right", "that is correct", "that is fine",
    "sounds good", "sounds great", "sounds right", "sounds fine", "sounds perfect",
    "looks good", "looks great", "looks right", "looks fine", "looks perfect", "all good"
  ])

  /// What may surround a yes without being one or taking anything from it.
  private static let padding = phrases([
    "um", "uh", "hmm", "oh", "ah", "well", "alright", "all right", "right", "good", "great", "cool",
    "nice", "and", "then", "so", "just", "now", "please", "thanks", "thank you", "to me", "it is"
  ])

  private static let longestPhrase = agreement.union(padding).map(\.count).max() ?? 0

  static func isYes(_ speech: String) -> Bool {
    guard !speech.contains(where: "?？".contains) else { return false }
    let words = words(in: speech)
    guard words.count <= maximumLength, let phrases = phrases(makingUp: words) else { return false }
    return phrases.contains(where: agreement.contains)
  }

  /// Splits the words into known phrases, the longest first; `nil` when a word belongs to none.
  private static func phrases(makingUp words: [String]) -> [[String]]? {
    var (found, rest): ([[String]], ArraySlice<String>) = ([], words[...])
    while !rest.isEmpty {
      guard let phrase = leadingPhrase(of: rest) else { return nil }
      found.append(phrase)
      rest = rest.dropFirst(phrase.count)
    }
    return found
  }

  private static func leadingPhrase(of words: ArraySlice<String>) -> [String]? {
    (1...longestPhrase).reversed().lazy
      .map { Array(words.prefix($0)) }
      .first { agreement.contains($0) || padding.contains($0) }
  }

  private static func phrases(_ texts: [String]) -> Set<[String]> { Set(texts.map(words)) }

  private static func words(in text: String) -> [String] {
    text.lowercased()
      .replacing("’", with: "'")
      .split { !($0.isLetter || $0.isNumber || $0 == "'") }
      .map(String.init)
  }
}
