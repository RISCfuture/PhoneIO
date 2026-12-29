/// Judges whether the voice has read a drafted instruction out to the person.
enum ReadBack {
  /// The share of the draft's words that must have been spoken.
  private static let requiredShare = 0.7

  /// Whether what the voice said takes in the draft, allowing for the odd word spoken differently.
  static func covers(_ draft: String, in spoken: String) -> Bool {
    let (wanted, said) = (words(in: draft), Set(words(in: spoken)))
    guard !wanted.isEmpty else { return true }
    let heard = wanted.count { said.contains($0) }
    return Double(heard) >= Double(wanted.count) * requiredShare
  }

  private static func words(in text: String) -> [String] {
    text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
  }
}
