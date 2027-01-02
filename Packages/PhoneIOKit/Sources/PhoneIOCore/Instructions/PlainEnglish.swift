import Foundation

/// Tells a request worded in everyday English, which the rules for risk can judge, from a command
/// line or another language, which they cannot.
enum PlainEnglish {
  /// The share of the words that must be everyday ones, the rest being names and terms.
  private static let requiredShare = 0.25

  /// The last letter of the Latin alphabet's extensions.
  private static let lastLatinLetter: Unicode.Scalar = "\u{24F}"

  /// Verbs of other languages that ask for something to be destroyed or turned off, which a
  /// sentence otherwise in English can carry.
  private static let foreignCommands: Set<String> = [
    "supprime", "supprimer", "supprimez", "efface", "effacer", "effacez", "borra", "borrar",
    "borre", "elimina", "eliminar", "elimine", "lösche", "löschen", "lösch", "entferne",
    "entfernen", "apaga", "apagar", "apague", "exclua", "excluir", "cancella", "cancellare",
    "verwijder", "desactiva", "désactive", "deaktiviere"
  ]

  /// Everyday words, leaving out those that other languages spell the same.
  private static let everydayWords: Set<String> = Set([
    "the", "and", "to", "for", "from", "with", "without", "into", "onto", "that", "this", "these",
    "those", "there", "here", "it", "its", "it's", "they", "them", "their", "you", "your", "i'd",
    "i'm", "i've", "my", "our", "be", "been", "are", "were", "has", "have", "does", "don't", "not",
    "should", "shall", "would", "could", "can", "will", "must", "may", "might", "what", "when",
    "where", "which", "who", "why", "how", "then", "than", "but", "if", "instead", "before",
    "after", "while", "until", "again", "also", "only", "just", "both", "each", "every", "any",
    "some", "other", "another", "same", "more", "less", "first", "second", "third", "last", "next",
    "new", "old", "one", "two", "three", "yes", "please", "okay", "ahead", "about", "above",
    "below", "between", "by", "up", "out", "off", "back", "choice", "option", "message", "file",
    "files", "line",
    "name", "names", "table", "button", "change", "changes", "error", "errors", "issue", "issues"
  ])
  .union(
    EnglishVerb.inflections(of: [
      "add", "allow", "answer", "ask", "avoid", "build", "bump", "call", "check", "choose", "clean",
      "close", "debug", "implement", "continue", "convert", "create", "delete", "drop", "enable",
      "explain", "extract",
      "find", "fix", "follow", "go", "handle", "hide", "improve", "increase", "keep", "leave",
      "let", "look", "lower", "make", "move", "need", "open", "pick", "proceed", "put", "raise",
      "read", "reduce", "refactor", "remove", "rename", "replace", "rewrite", "return", "run",
      "send", "set", "show", "simplify", "skip", "sort", "split", "start", "stop", "switch", "take",
      "tell", "try", "turn", "update", "use", "wait", "work", "wrap", "write"
    ])
  )

  private static let commandTools: Set<String> = [
    "sudo", "ssh", "scp", "kubectl", "helm", "terraform", "tofu", "pulumi", "ansible", "gcloud",
    "heroku", "flyctl", "wrangler", "psql", "mongosh", "systemctl", "launchctl", "crontab"
  ]

  /// What can be run without harm: a project's own checks, or something already spoken of.
  private static let harmlessToRun: Set<String> = [
    "test", "tests", "suite", "suites", "spec", "specs", "lint", "linter", "linters", "swiftlint",
    "eslint", "format", "formatter", "prettier", "build", "builds", "check", "checks", "typecheck",
    "benchmark", "benchmarks", "app", "simulator", "preview", "it", "them", "these", "those",
    "status", "diff", "log"
  ]

  /// The words after “run” that do not say what to run, as in “run on iOS” or “run faster”.
  private static let circumstances: Set<String> = [
    "on", "in", "at", "as", "and", "or", "but", "when", "while", "with", "without", "before",
    "after", "against", "from", "until", "once", "twice", "again", "only", "faster", "slower",
    "locally", "here", "there", "first", "last", "now", "every", "concurrently"
  ]
  private static let describingWhatRuns: Set<String> = [
    "the", "a", "an", "all", "full", "whole", "entire", "our", "your", "my", "unit", "ui", "new",
    "quick", "existing", "failing", "relevant", "related", "affected", "remaining", "other",
    "usual", "through", "of", "git", "npm", "pnpm", "yarn", "swift", "cargo"
  ]
  private static let nounMarkers: Set<String> = ["the", "a", "an", "each", "every", "dry"]

  /// Whether the text reads as plain English.
  ///
  /// - Parameter known: Words that count as everyday ones here, such as those of a question that
  ///   the text answers.
  static func covers(_ text: String, knowing known: Set<String> = []) -> Bool {
    guard text.contains(where: \.isLetter) else { return !hasShellSyntax(text) }
    return isLatin(text) && !readsAsCommand(text) && !holdsForeignCommand(text)
      && isEverydayEnglish(text, knowing: known)
  }

  private static func holdsForeignCommand(_ text: String) -> Bool {
    !foreignCommands.isDisjoint(with: words(in: text))
  }

  private static func isLatin(_ text: String) -> Bool {
    text.unicodeScalars.allSatisfy { !$0.properties.isAlphabetic || $0 <= lastLatinLetter }
  }

  private static func isEverydayEnglish(_ text: String, knowing known: Set<String>) -> Bool {
    let words = text.split(whereSeparator: \.isWhitespace).flatMap(wordsOutsideCode)
    guard !words.isEmpty else { return false }
    let everyday = words.count { everydayWords.contains($0) || known.contains($0) }
    return Double(everyday) >= Double(words.count) * requiredShare
  }

  /// The lowercased words of a stretch of text without spaces; none for a path, a call or a
  /// number.
  private static func wordsOutsideCode(in stretch: Substring) -> [String] {
    let bare = String(stretch.trimming { $0.isPunctuation || $0 == "`" })
    guard !bare.contains(/[.\/_(){}\[\]<>=$#@\\0-9]/) else { return [] }
    return bare.lowercased()
      .replacing("’", with: "'")
      .split { !($0.isLetter || $0 == "'") }
      .map(String.init)
  }

  // MARK: Commands

  private static func readsAsCommand(_ text: String) -> Bool {
    hasShellSyntax(text)
      || !commandTools.isDisjoint(with: words(in: text))
      || text.split(separator: /[.,;:!?](?=\s|$)|\n/).contains { runsSomethingUnknown($0) }
  }

  /// Whether the text holds an option such as `--force`, other than one spoken of as “the
  /// `--force` flag”, or chains commands.
  private static func hasShellSyntax(_ text: String) -> Bool {
    text.contains(/(?:^|[\s`'"(])--?(?>[A-Za-z][\w\-]*)(?![`'"]?\s+(?:flag|option|switch)\b)/)
      || text.contains(/&&|\|\||\$\(|\|\s*(?:sh|bash|zsh|xargs)\b/)
  }

  /// Whether a clause asks to run something other than a project's own checks.
  private static func runsSomethingUnknown(_ clause: Substring) -> Bool {
    let words = words(in: clause)
    return words.indices.contains { index in
      guard ["run", "running", "rerun", "execute", "executing"].contains(words[index]),
        !words[..<index].suffix(1).contains(where: nounMarkers.contains),
        let object = words[(index + 1)...].first(where: { !describingWhatRuns.contains($0) })
      else { return false }
      return !harmlessToRun.contains(object) && !circumstances.contains(object)
    }
  }

  private static func words(in text: some StringProtocol) -> [String] {
    text.lowercased().split { !$0.isLetter }.map(String.init)
  }
}

extension Substring {
  fileprivate func trimming(while isUnwanted: (Character) -> Bool) -> Substring {
    let start = drop(while: isUnwanted)
    guard let end = start.lastIndex(where: { !isUnwanted($0) }) else { return "" }
    return start[...end]
  }
}

/// The regular forms of English verbs.
enum EnglishVerb {
  static func inflections(of verbs: [String]) -> Set<String> {
    Set(
      verbs.flatMap { verb in
        let stem = verb.hasSuffix("e") ? String(verb.dropLast()) : verb
        let doubled = verb + verb.suffix(1)
        return [
          verb, verb + "s", verb + "es", stem + "ed", stem + "ing", doubled + "ed", doubled + "ing"
        ]
      }
    )
  }
}
