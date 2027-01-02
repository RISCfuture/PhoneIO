/// How far a reply rests on what it answers, as “yes” or “the second one” does, when it does not
/// say what to do wholly in its own words.
public enum Deference: Sendable {
  /// The reply means nothing without what it answers: a short agreement, refusal or pointer.
  case whole

  /// The reply opens by agreeing or declining, and goes on to say more of its own.
  case opening

  /// The most words of a reply too brief to say what to do by itself.
  private static let briefLength = 4

  /// The most words of a reply that can rest wholly on what it answers.
  private static let shortLength = 12

  private static let openings: Set<String> = [
    "yes", "yeah", "yep", "yup", "ok", "okay", "sure", "correct", "confirmed", "agreed",
    "absolutely", "definitely", "exactly", "proceed", "go", "no", "nope", "nah"
  ]

  private static let choices: Set<String> = [
    "option", "options", "choice", "choices", "one", "ones", "first", "second", "third", "fourth",
    "former", "latter", "last", "both", "either", "neither", "1", "2", "3", "4"
  ]

  /// What points back at what was said, in a reply or in a question.
  private static let references: Set<String> = [
    "same", "all", "everything", "suggested", "it", "that", "this", "them", "these", "those", "so",
    "ahead", "proceed"
  ]

  /// Judges `reply`; `nil` when it stands alone.
  public init?(of reply: String) {
    let words = Self.words(in: reply)
    guard let first = words.first, words.count > Self.briefLength else {
      self = .whole
      return
    }
    let opensByAnswering = Self.openings.contains(first)
    let pointsBack = !Self.choices.union(Self.references).isDisjoint(with: words)
    if words.count <= Self.shortLength, opensByAnswering || pointsBack {
      self = .whole
    } else if opensByAnswering {
      self = .opening
    } else {
      return nil
    }
  }

  /// Whether `reply` names one of several choices put to the person, as in “option 2”.
  public static func pointsAtChoice(_ reply: String) -> Bool {
    let words = words(in: reply)
    return words.count <= shortLength && !choices.isDisjoint(with: words)
  }

  /// Whether a question leaves what it asks about to what was said before it, as “Shall I go
  /// ahead?” does.
  public static func pointsBack(_ question: String) -> Bool {
    let words = words(in: question)
    return words.count <= briefLength || !references.isDisjoint(with: words)
  }

  private static func words(in reply: String) -> [String] {
    reply.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init)
  }
}
