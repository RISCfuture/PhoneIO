import Foundation

/// Finds the lines of a folder that match a regular expression, with ripgrep or else grep.
///
/// A file that may hold secrets is searched as it reads once they are blanked out, so that whether
/// a pattern matches says nothing about them.
///
/// Only ripgrep leaves out the files `.gitignore` names; grep searches them too.
struct CodeSearch: Sendable {
  private static let grep = URL(filePath: "/usr/bin/grep")
  private static let maxMatchesPerFile = 5
  private static let noMatchStatus: Int32 = 1

  let root: URL
  var ripgrep = CommandLineTools.find("rg")

  private var ripgrepLineFlags: [String] {
    // Line text is read from the files afterwards; one column keeps it out of the output.
    [
      "--line-number", "--no-heading", "--color=never", "--null", "--sort=path",
      "--max-count=\(Self.maxMatchesPerFile)", "--max-columns=1"
    ]
  }

  private var ripgrepScope: [String] {
    ["--no-config", "--no-require-git"] + ProjectFolder.secretGlobs.map { "--iglob=!\($0)" }
  }

  /// - Returns: The matching lines, located by path relative to the root.
  func matches(pattern: String, glob: String?) async throws -> [Match] {
    var found = try await fileMatches(pattern: pattern, glob: glob)
    var suspects = try await suspectPaths(glob: glob)
    // A --glob that includes files overrides .gitignore, so ignored files are dropped here.
    if let ripgrep, glob != nil {
      let searchable = try await searchablePaths(ripgrep)
      found = found.filter { searchable.contains($0.path) }
      suspects.formIntersection(searchable)
    }
    let redacted = try await redactedMatches(pattern: pattern, paths: suspects.sorted())
    return (found.filter { !suspects.contains($0.path) } + redacted)
      .sorted { ($0.path, $0.line) < ($1.path, $1.line) }
  }

  /// Matches in the files as they are on disk.
  private func fileMatches(pattern: String, glob: String?) async throws -> [Match] {
    guard let ripgrep else {
      let arguments = grepArguments(["-n"], pattern: pattern, glob: glob)
      return try await run(Self.grep, arguments: arguments, in: root)
    }
    let arguments = ripgrepArguments(ripgrepLineFlags, pattern: pattern, glob: glob)
    return try await run(ripgrep, arguments: arguments, in: root)
  }

  /// The files holding text that ``SecretScan`` may blank out, whatever is being searched for.
  private func suspectPaths(glob: String?) async throws -> Set<String> {
    let arguments =
      ripgrep == nil
      ? grepArguments(["-l", "-i"], pattern: SecretScan.cue, glob: glob)
      : ripgrepArguments(
        ["--files-with-matches", "--ignore-case", "--null"],
        pattern: SecretScan.cue,
        glob: glob
      )
    // Error messages are left out: one run into a path would drop that file from the set.
    let output = try await ChildProcess.run(
      ripgrep ?? Self.grep,
      arguments: arguments,
      capturesErrors: false
    )
    let paths = output.text.split(separator: "\0").map { relativePath(String($0), to: root) }
    guard !paths.isEmpty || output.status <= Self.noMatchStatus else { throw SearchFailure() }
    return Set(paths)
  }

  /// Searches redacted copies of the files, leaving out any that may not be read.
  private func redactedMatches(pattern: String, paths: [String]) async throws -> [Match] {
    guard !paths.isEmpty else { return [] }
    let copies = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: copies, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: copies) }
    try await writeRedactedCopies(of: paths, to: copies)

    let flags =
      ripgrep == nil
      ? ["-rnEI", "--null", "-m", "\(Self.maxMatchesPerFile)"]
      : ripgrepLineFlags + ["--no-config", "--no-ignore"]
    let matches = try await run(
      ripgrep ?? Self.grep,
      arguments: flags + ["-e", pattern, "--", copies.path],
      in: copies
    )
    // Each copy is named for its file's place in `paths`.
    return matches.compactMap { match in
      Int(match.path).map { .init(path: paths[$0], line: match.line) }
    }
  }

  /// Redaction is the slow part of a search, so the files are redacted concurrently.
  private func writeRedactedCopies(of paths: [String], to directory: URL) async throws {
    let folder = ProjectFolder(root: root)
    try await withThrowingTaskGroup { group in
      for (index, path) in paths.enumerated() {
        group.addTask {
          try Task.checkCancellation()
          guard let lines = try? folder.lines(of: path) else { return }
          try lines.joined(separator: "\n")
            .write(to: directory.appending(path: "\(index)"), atomically: false, encoding: .utf8)
        }
      }
      try await group.waitForAll()
    }
  }

  private func ripgrepArguments(_ flags: [String], pattern: String, glob: String?) -> [String] {
    var arguments = flags + ["--max-filesize=\(ProjectFolder.maxFileBytes)"]
    if let glob { arguments.append("--glob=\(anchoredAnywhere(glob))") }
    return arguments + ripgrepScope + ["-e", pattern, "--", root.path]
  }

  private func searchablePaths(_ ripgrep: URL) async throws -> Set<String> {
    let arguments = ["--files", "--null"] + ripgrepScope + ["--", root.path]
    let output = try await ChildProcess.run(ripgrep, arguments: arguments)
    return Set(output.text.split(separator: "\0").map { relativePath(String($0), to: root) })
  }

  private func grepArguments(_ flags: [String], pattern: String, glob: String?) -> [String] {
    var arguments = ["-rEI", "--null", "-m", "\(Self.maxMatchesPerFile)"] + flags
    // The last glob to match a file decides it, so the excludes follow the include.
    if let glob { arguments.append("--include=\(URL(filePath: glob).lastPathComponent)") }
    arguments += ProjectFolder.secretGlobs.flatMap { ["--exclude=\($0)", "--exclude-dir=\($0)"] }
    return arguments + ["-e", pattern, "--", root.path]
  }

  /// Both tools are given an absolute folder, so a glob with a slash has to match below any parent.
  private func anchoredAnywhere(_ glob: String) -> String {
    let isExclusion = glob.hasPrefix("!")
    let body = String(glob.drop { $0 == "!" })
    guard body.contains("/"), !body.hasPrefix("**/") else { return glob }
    return "\(isExclusion ? "!" : "")**/\(body.drop { $0 == "/" })"
  }

  private func run(_ executable: URL, arguments: [String], in directory: URL) async throws
    -> [Match]
  {
    let output = try await ChildProcess.run(executable, arguments: arguments)
    let matches = output.text.split(separator: "\n").compactMap { match(in: $0, under: directory) }
    guard !matches.isEmpty || output.status <= Self.noMatchStatus else { throw SearchFailure() }
    return matches
  }

  private func match(in line: Substring, under directory: URL) -> Match? {
    let fields = line.split(separator: "\0", maxSplits: 1)
    guard
      fields.count == 2,
      let number = Int(fields[1].prefix { $0 != ":" })
    else { return nil }
    return .init(path: relativePath(String(fields[0]), to: directory), line: number)
  }

  private func relativePath(_ path: String, to directory: URL) -> String {
    String(path.trimmingPrefix("\(directory.path)/"))
  }

  struct Match: Sendable {
    let path: String
    let line: Int
  }

  struct SearchFailure: Error {}
}
