/// Blanks out substrings that look like secrets.
///
/// This goes by the shape of a secret and the name it is given, so it can miss one.
///
/// Every pattern takes time linear in the length of the text: none retries a run of characters
/// from each place inside it.
enum SecretScan {
  private static let placeholder = "[redacted]"

  /// A case-insensitive pattern, readable by ripgrep and `grep -E` alike, found in any line that
  /// ``redact(_:)`` changes.
  static let cue =
    #"pass|pwd|secret|token|api[_-]?key|access[_-]?key|private[_ -]?key|authorization|bearer"#
    + #"|://[^[:space:]/:@]*:[^[:space:]]+@"#
    + #"|_auth|whsec_|sg\.[a-z0-9_-]|hooks\.slack\.com/"#
    + #"|sk-|gh[pousr]_|github_pat_|akia|asia|[sr]k_(live|test)_|aiza|xox[abprs]-|eyj"#

  /// The text with secrets replaced, keeping the same number of lines.
  static func redact(_ text: String) -> String {
    redactAssignments(
      redactEnvironmentLines(redactCredentials(redactTokens(redactPrivateKeys(text))))
    )
  }

  private static func redactPrivateKeys(_ text: String) -> String {
    let block =
      /-----BEGIN [A-Z0-9 ]*PRIVATE KEY(?: BLOCK)?-----[\s\S]*?(?:-----END [A-Z0-9 ]*PRIVATE KEY(?: BLOCK)?-----|\z)/
    return text.replacing(block) { match in
      match.output
        .split(separator: "\n", omittingEmptySubsequences: false)
        .map { _ in placeholder }
        .joined(separator: "\n")
    }
  }

  private static func redactTokens(_ text: String) -> String {
    let apiKey = /\bsk-[A-Za-z0-9_\-]{20,}/.wordBoundaryKind(.simple)
    let gitHubToken = /(?:gh[pousr]_|github_pat_)[A-Za-z0-9_]{16,}/
    let awsAccessKeyID = /(?:AKIA|ASIA)[0-9A-Z]{16}/
    let paymentKey = /\b[sr]k_(?:live|test)_[A-Za-z0-9]{16,}/
    let webhookSecret = /whsec_[A-Za-z0-9+\/=]{16,}/
    let mailKey = /SG\.[A-Za-z0-9_\-]{16,}\.[A-Za-z0-9_\-]{16,}/
    let googleKey = /AIza[0-9A-Za-z_\-]{35}/
    let slackToken = /xox[abprs]-[A-Za-z0-9\-]{10,}/
    let slackWebhook = /(hooks\.slack\.com\/(?:services|workflows|triggers)\/)[A-Za-z0-9_\/\-]+/

    return redactWebTokens(
      text
        .replacing(apiKey, with: placeholder)
        .replacing(gitHubToken, with: placeholder)
        .replacing(awsAccessKeyID, with: placeholder)
        .replacing(paymentKey, with: placeholder)
        .replacing(webhookSecret, with: placeholder)
        .replacing(mailKey, with: placeholder)
        .replacing(googleKey, with: placeholder)
        .replacing(slackToken, with: placeholder)
        .replacing(slackWebhook) { "\($0.output.1)\(placeholder)" }
    )
  }

  /// A web token is three dotted parts, the first of which holds `eyJ` and starts the token.
  private static func redactWebTokens(_ text: String) -> String {
    let dottedRun = /[A-Za-z0-9_.\-]+/
    return text.replacing(dottedRun) { redactWebTokens(in: $0.output) }
  }

  private static func redactWebTokens(in run: Substring) -> String {
    guard run.contains("eyJ") else { return String(run) }
    let parts = run.split(separator: ".", omittingEmptySubsequences: false)
    var kept: [String] = []
    var index = 0
    while index < parts.count {
      if let start = webTokenStart(in: parts, at: index) {
        kept.append("\(parts[index][..<start])\(placeholder)")
        index += 3
      } else {
        kept.append(String(parts[index]))
        index += 1
      }
    }
    return kept.joined(separator: ".")
  }

  /// Where in the part at `index` a web token starts, if one does.
  private static func webTokenStart(in parts: [Substring], at index: Int) -> String.Index? {
    guard
      index + 2 < parts.count, !parts[index + 1].isEmpty, !parts[index + 2].isEmpty,
      let header = parts[index].firstRange(of: "eyJ"), header.upperBound < parts[index].endIndex
    else { return nil }
    return header.lowerBound
  }

  /// Passwords inside addresses, and what follows `Authorization` or `Bearer`.
  private static func redactCredentials(_ text: String) -> String {
    let authorization =
      /(Authorization["']?[ \t]*[:=][ \t]*["']?(?:(?:Bearer|Basic|Token)[ \t]+)?)[^\s"']{8,}/
      .ignoresCase()
    let bearer = /(\bBearer[ \t]+)(?=[A-Za-z0-9._~+\/\-]*[0-9])[A-Za-z0-9._~+\/\-]{16,}=*/

    return redactAddressPasswords(text)
      .replacing(authorization) { "\($0.output.1)\(placeholder)" }
      .replacing(bearer) { "\($0.output.1)\(placeholder)" }
  }

  /// A password in an address runs up to the last `@` before white space.
  ///
  /// Each run of other characters is scanned once, and the bounded scheme length keeps that scan
  /// linear.
  private static func redactAddressPasswords(_ text: String) -> String {
    let word = /\S+/
    return text.replacing(word) { redactAddressPassword(in: $0.output) }
  }

  private static func redactAddressPassword(in word: Substring) -> String {
    let schemeAndUser = /[A-Za-z][A-Za-z0-9+.\-]{0,31}:\/\/[^\s\/:@]*:/
    guard
      word.contains("://"),
      let prefix = word.firstMatch(of: schemeAndUser),
      let at = word[prefix.range.upperBound...].lastIndex(of: "@"),
      at > prefix.range.upperBound
    else { return String(word) }
    return "\(word[..<prefix.range.upperBound])\(placeholder)\(word[at...])"
  }

  /// Whole values of `NAME=value` lines whose upper-case name says they are secret, whatever the
  /// value holds. A password's value may be of any length; another secret's is at least 8
  /// characters.
  private static func redactEnvironmentLines(_ text: String) -> String {
    let line = /^([ \t]*(?:export[ \t]+)?([A-Z0-9_]+)=)(\S[^\n]*)$/
      .anchorsMatchLineEndings()

    let names = SecretNames()

    return text.replacing(line) { match in
      let (whole, assignment, name, value) = match.output
      let isSecret = names.isPassword(name) || (names.isKey(name) && value.count >= 8)
      return isSecret ? "\(assignment)\(placeholder)" : String(whole)
    }
  }

  /// Values given to a secret's name by `=`, `:` and the like.
  ///
  /// Names are taken a whole run at a time, and a value that turns out to be part of a call is
  /// not read again from a name inside it.
  private static func redactAssignments(_ text: String) -> String {
    let run = /[A-Za-z0-9_\-]+/
    let names = SecretNames()
    let reader = AssignmentReader()
    var redacted = ""
    var copied = text.startIndex
    var passed = text.startIndex

    for name in text.matches(of: run) where name.range.lowerBound >= copied {
      let isPassword = names.isPassword(name.output)
      guard
        isPassword || names.isKey(name.output),
        let assigned = reader.assignment(in: text, after: name.range.upperBound, passing: passed)
      else { continue }
      passed = max(passed, assigned.value.upperBound)
      guard assigned.isSecret(in: text, asPassword: isPassword) else { continue }
      redacted += text[copied..<assigned.value.lowerBound]
      redacted += placeholder
      copied = assigned.value.upperBound
    }
    return redacted + text[copied...]
  }

  /// Tells from a name what kind of secret its value is. The patterns are built once for all the
  /// names of a text, since building one costs far more than matching it.
  private struct SecretNames {
    private let password = /password|passwd|passphrase|pwd|(?:^|[^a-z])pass(?![a-z])/.ignoresCase()
    private let camelCasePassword = /[a-z]Pass(?![a-z])/
    private let key = /secret|token|api[_\-]?key|access[_\-]?key|private[_\-]?key|_auth(?![a-z])/
      .ignoresCase()

    /// Whether a name says its value is a password, which is a secret however short.
    func isPassword(_ name: Substring) -> Bool {
      name.contains(password) || name.contains(camelCasePassword)
    }

    /// Whether a name says its value is some other secret.
    func isKey(_ name: Substring) -> Bool {
      name.contains(key)
    }
  }

  /// Reads the value that follows a name.
  private struct AssignmentReader {
    private let operation =
      /["']?[ \t]*(?::[ \t]*[A-Za-z_][A-Za-z0-9_.?!]*[ \t]*=|:=|=>|:|=)[ \t]*/
    private let quoted = /"([^"\n]*+)"|'([^'\n]*+)'/
    private let bare = /[^\s"'(),;]++/

    /// - Parameter passed: Where the last unquoted value read ends; one starting before it is not
    ///   read again.
    func assignment(in text: String, after nameEnd: String.Index, passing passed: String.Index)
      -> Assignment?
    {
      guard let assigns = text[nameEnd...].prefixMatch(of: operation) else { return nil }
      let start = assigns.range.upperBound
      let isTight = text[nameEnd..<start] == "="

      if let match = text[start...].prefixMatch(of: quoted) {
        guard let content = match.output.1 ?? match.output.2 else { return nil }
        let value = content.startIndex..<content.endIndex
        return .init(value: value, isQuoted: true, isTight: isTight)
      }
      guard start >= passed, let match = text[start...].prefixMatch(of: bare) else { return nil }
      return .init(value: match.range, isQuoted: false, isTight: isTight)
    }
  }

  /// A value following a name, inside its quotes when it has them.
  private struct Assignment {
    private static let shortestKey = 8

    /// Words that stand where a value would but hold nothing secret.
    private static let literals: Set<String> = [
      "bool", "empty", "false", "int", "nil", "none", "null", "str", "string", "true", "undefined"
    ]

    let value: Range<String.Index>
    let isQuoted: Bool

    /// Whether the operator is a bare `=` with nothing around it, as in `.env` files, connection
    /// strings and query strings.
    let isTight: Bool

    /// A key has to be long enough not to be a word of the code. A password may be short when it
    /// is quoted, tightly assigned or the last thing on its line.
    func isSecret(in text: String, asPassword isPassword: Bool) -> Bool {
      let content = text[value]
      if !isQuoted, isCall(in: text) { return false }
      if content.count >= Self.shortestKey { return true }
      guard isPassword, !content.isEmpty else { return false }
      return isQuoted || (isWorthHiding(content) && (isTight || endsLine(in: text)))
    }

    /// Unquoted values running into a bracket are calls rather than literals.
    private func isCall(in text: String) -> Bool {
      guard value.upperBound < text.endIndex else { return false }
      return text[value.upperBound] == "(" || text[value.upperBound] == ")"
    }

    private func isWorthHiding(_ content: Substring) -> Bool {
      content.contains { $0.isLetter || $0.isNumber }
        && !Self.literals.contains(content.lowercased())
    }

    private func endsLine(in text: String) -> Bool {
      let rest = text[value.upperBound...].drop { $0 == " " || $0 == "\t" }
      return rest.first.map { $0.isNewline || $0 == "#" } ?? true
    }
  }
}
