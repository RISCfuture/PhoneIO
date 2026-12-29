/// Decides whether what a person said is a plain yes.
///
/// It errs toward no: anything that hedges, objects or asks for a change is not a yes.
enum Affirmation {
  private static let agreeing: Set<String> = [
    "yes", "yeah", "yep", "yup", "correct", "right", "send", "ok", "okay", "sure", "confirm",
    "confirmed", "go", "perfect", "exactly", "good", "great", "fine", "do", "please", "affirmative"
  ]

  private static let objecting: Set<String> = [
    "no", "nope", "not", "don’t", "dont", "don't", "wait", "stop", "cancel", "change", "instead",
    "actually", "hold", "but", "except", "wrong", "never", "isn’t", "isn't", "without", "rather"
  ]

  static func isYes(_ speech: String) -> Bool {
    let words = Set(
      speech.lowercased()
        .split { !($0.isLetter || $0 == "’" || $0 == "'") }
        .map(String.init)
    )
    return !words.isDisjoint(with: agreeing) && words.isDisjoint(with: objecting)
  }
}
