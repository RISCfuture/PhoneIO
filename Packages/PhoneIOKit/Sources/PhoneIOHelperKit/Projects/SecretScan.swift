/// Blanks out substrings that look like secrets.
enum SecretScan {
  private static let placeholder = "[redacted]"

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
    let googleKey = /AIza[0-9A-Za-z_\-]{35}/
    let slackToken = /xox[abprs]-[A-Za-z0-9\-]{10,}/
    let webToken = /eyJ[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+/

    return
      text
      .replacing(apiKey, with: placeholder)
      .replacing(gitHubToken, with: placeholder)
      .replacing(awsAccessKeyID, with: placeholder)
      .replacing(paymentKey, with: placeholder)
      .replacing(googleKey, with: placeholder)
      .replacing(slackToken, with: placeholder)
      .replacing(webToken, with: placeholder)
  }

  /// Passwords inside addresses, up to the last `@` before white space, and what follows
  /// `Authorization` or `Bearer`.
  private static func redactCredentials(_ text: String) -> String {
    let addressPassword = /([A-Za-z][A-Za-z0-9+.\-]*:\/\/[^\s\/:@]*:)\S+@/
    let authorization =
      /(Authorization["']?[ \t]*[:=][ \t]*["']?(?:(?:Bearer|Basic|Token)[ \t]+)?)[^\s"']{8,}/
      .ignoresCase()
    let bearer = /(\bBearer[ \t]+)(?=[A-Za-z0-9._~+\/\-]*[0-9])[A-Za-z0-9._~+\/\-]{16,}=*/

    return
      text
      .replacing(addressPassword) { "\($0.output.1)\(placeholder)@" }
      .replacing(authorization) { "\($0.output.1)\(placeholder)" }
      .replacing(bearer) { "\($0.output.1)\(placeholder)" }
  }

  /// Whole values of `NAME=value` lines whose upper-case name says they are secret, whatever the
  /// value holds.
  private static func redactEnvironmentLines(_ text: String) -> String {
    let line =
      /^([ \t]*(?:export[ \t]+)?[A-Z0-9_]*(?:PASSWORD|PASSWD|SECRET|TOKEN|API_?KEY|ACCESS_?KEY|PRIVATE_?KEY)[A-Z0-9_]*=)\S[^\n]{7,}$/
      .anchorsMatchLineEndings()

    return text.replacing(line) { "\($0.output.1)\(placeholder)" }
  }

  /// Unquoted values containing `(` are calls rather than literals, and stay.
  private static func redactAssignments(_ text: String) -> String {
    let assignment =
      /((?:password|passwd|secret|token|api[_\-]?key|access[_\-]?key|private[_\-]?key)[A-Za-z0-9_\-]*["']?[ \t]*(?::[ \t]*[A-Za-z_][A-Za-z0-9_.?!]*[ \t]*=|:=|=>|:|=)[ \t]*)(?:(["'])(?:(?!\2)[^\n]){8,}\2|[^\s"'(),;]{8,}(?![^\s"',;]))/
      .ignoresCase()

    return text.replacing(assignment) { match in
      let quote = match.output.2.map(String.init) ?? ""
      return "\(match.output.1)\(quote)\(placeholder)\(quote)"
    }
  }
}
