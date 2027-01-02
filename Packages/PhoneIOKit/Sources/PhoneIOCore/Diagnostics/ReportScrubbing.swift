/// The rules for what may leave the device in a crash report.
///
/// Redaction of text is best effort: it recognizes the shapes of addresses and paths, so a bare
/// file or folder name, or a relative path of one folder and an extensionless name, passes through.
///
/// A path is taken to run to the end of its line, because a folder name may contain spaces and
/// nothing in the surrounding text says where one stops. A message that mentions a path early
/// therefore loses the rest of its sentence.
public enum ReportScrubbing {
  /// What every redacted run is replaced with.
  public static let placeholder = "⟨redacted⟩"

  /// The context entries that describe the build and the class of hardware and system it ran on.
  private static let diagnosticContextKeys: [String: Set<String>] = [
    "app": [
      "app_build", "app_id", "app_identifier", "app_memory", "app_name", "app_start_time",
      "app_version", "build_type", "in_foreground", "is_active"
    ],
    "device": [
      "arch", "family", "free_memory", "memory_size", "model", "model_id", "simulator"
    ],
    "os": ["build", "name", "version"]
  ]

  /// The string with every address and path in it replaced.
  ///
  /// The source location a Swift runtime failure names, such as `Module/File.swift:12: Fatal
  /// error`, is left alone: it names a file of the code that failed.
  public static func redacted(_ string: String) -> String {
    redactingRelativePaths(in: redactingAbsolutePaths(in: redactingAddresses(in: string)))
  }

  /// The value with every string in it redacted, however deeply it is nested.
  public static func redacted(_ value: Any) -> Any {
    switch value {
      case let string as String: redacted(string)
      case let values as [String: Any]: values.mapValues(redacted)
      case let values as [Any]: values.map(redacted)
      default: value
    }
  }

  /// The event context reduced to what helps diagnose a crash. Identifiers, locale, time zone and
  /// anything else not listed are dropped.
  public static func diagnosticContext(
    _ context: [String: [String: Any]]
  ) -> [String: [String: Any]] {
    Dictionary(
      uniqueKeysWithValues: context.compactMap { name, entries in
        diagnosticContextKeys[name].map { keys in (name, entries.filter { keys.contains($0.key) }) }
      }
    )
  }

  private static func redactingAddresses(in string: String) -> String {
    let url = #/[A-Za-z][A-Za-z0-9+.\-]*://\S*/#
    let email = #/[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}/#
    return
      string
      .replacing(url, with: placeholder)
      .replacing(email, with: placeholder)
  }

  /// The slash must not follow another slash or a word character, which keeps this out of
  /// `and/or`, `N/A` and `1/2`.
  private static func redactingAbsolutePaths(in string: String) -> String {
    let path = #/(?<lead>^|[^/\w~])(?:~?/[^\s/][^\n]*)/#
    return string.replacing(path) { "\($0.lead)\(placeholder)" }
  }

  private static func redactingRelativePaths(in string: String) -> String {
    string
      .split(separator: "\n", omittingEmptySubsequences: false)
      .map(redactingRelativePath)
      .joined(separator: "\n")
  }

  private static func redactingRelativePath(in line: Substring) -> String {
    let slashed = #/(?:[^\s/:"“”()\[\]{}<>=,;⟨⟩]*/)+[^\s/:"“”()\[\]{}<>=,;⟨⟩]*/#
    let path = line.matches(of: slashed).first { match in
      looksLikePath(match.output) && !isSourceLocation(match.range, in: line)
    }
    guard let path else { return String(line) }
    return line[..<path.range.lowerBound] + placeholder
  }

  /// Whether a run of text with slashes in it is a path rather than prose like `and/or` or a
  /// date: it has two slashes, starts at a home folder, or ends in a file extension.
  private static func looksLikePath(_ candidate: Substring) -> Bool {
    let fileName = #/.*\.[A-Za-z][A-Za-z0-9]*\.?/#
    guard candidate.contains(where: \.isLetter) else { return false }
    return candidate.count { $0 == "/" } > 1 || candidate.hasPrefix("~")
      || candidate.split(separator: "/").last?.wholeMatch(of: fileName) != nil
  }

  private static func isSourceLocation(_ range: Range<String.Index>, in line: Substring) -> Bool {
    let sourceFile = #/\w+/[\w+\-]+\.swift/#
    let failure = #/:\d+: (?:Fatal error|Precondition failed|Assertion failed)/#
    let lineNumber = #/, line \d+/#
    guard line[range].wholeMatch(of: sourceFile) != nil else { return false }
    let rest = line[range.upperBound...]
    return rest.prefixMatch(of: failure) != nil
      || line[..<range.lowerBound].hasSuffix("file ") && rest.prefixMatch(of: lineNumber) != nil
  }
}
