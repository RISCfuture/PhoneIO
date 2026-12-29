import Foundation

/// Finds the lines of a folder that match a regular expression, with ripgrep or else grep.
///
/// Only ripgrep leaves out the files `.gitignore` names; grep searches them too.
struct CodeSearch: Sendable {
  private static let grep = URL(filePath: "/usr/bin/grep")
  private static let maxMatchesPerFile = 5
  private static let noMatchStatus: Int32 = 1

  let root: URL
  var ripgrep = CommandLineTools.find("rg")

  private var ripgrepScope: [String] {
    ["--no-config", "--no-require-git"] + ProjectFolder.secretGlobs.map { "--iglob=!\($0)" }
  }

  /// - Returns: The matching lines, located by path relative to the root.
  func matches(pattern: String, glob: String?) async throws -> [Match] {
    guard let ripgrep else { return try await grepMatches(pattern: pattern, glob: glob) }
    let found = try await ripgrepMatches(ripgrep, pattern: pattern, glob: glob)
    guard glob != nil, !found.isEmpty else { return found }
    // A --glob that includes files overrides .gitignore, so ignored files are dropped here.
    let searchable = try await searchablePaths(ripgrep)
    return found.filter { searchable.contains($0.path) }
  }

  private func ripgrepMatches(_ ripgrep: URL, pattern: String, glob: String?) async throws
    -> [Match]
  {
    // Line text is read from the files afterwards; one column keeps it out of the output.
    var arguments = [
      "--line-number", "--no-heading", "--color=never", "--null", "--sort=path",
      "--max-count=\(Self.maxMatchesPerFile)", "--max-columns=1",
      "--max-filesize=\(ProjectFolder.maxFileBytes)"
    ]
    if let glob { arguments.append("--glob=\(anchoredAnywhere(glob))") }
    arguments += ripgrepScope + ["-e", pattern, "--", root.path]
    return try await run(ripgrep, arguments: arguments)
  }

  private func searchablePaths(_ ripgrep: URL) async throws -> Set<String> {
    let arguments = ["--files", "--null"] + ripgrepScope + ["--", root.path]
    let output = try await ChildProcess.run(ripgrep, arguments: arguments)
    return Set(output.text.split(separator: "\0").map { relativePath(String($0)) })
  }

  private func grepMatches(pattern: String, glob: String?) async throws -> [Match] {
    var arguments = ["-rnEI", "--null", "-m", "\(Self.maxMatchesPerFile)"]
    // The last glob to match a file decides it, so the excludes follow the include.
    if let glob { arguments.append("--include=\(URL(filePath: glob).lastPathComponent)") }
    arguments += ProjectFolder.secretGlobs.flatMap { ["--exclude=\($0)", "--exclude-dir=\($0)"] }
    arguments += ["-e", pattern, "--", root.path]
    return try await run(Self.grep, arguments: arguments)
  }

  /// Both tools are given an absolute folder, so a glob with a slash has to match below any parent.
  private func anchoredAnywhere(_ glob: String) -> String {
    let isExclusion = glob.hasPrefix("!")
    let body = String(glob.drop { $0 == "!" })
    guard body.contains("/"), !body.hasPrefix("**/") else { return glob }
    return "\(isExclusion ? "!" : "")**/\(body.drop { $0 == "/" })"
  }

  private func run(_ executable: URL, arguments: [String]) async throws -> [Match] {
    let output = try await ChildProcess.run(executable, arguments: arguments)
    let matches = output.text.split(separator: "\n").compactMap { match(in: $0) }
    guard !matches.isEmpty || output.status <= Self.noMatchStatus else { throw SearchFailure() }
    return matches
  }

  private func match(in line: Substring) -> Match? {
    let fields = line.split(separator: "\0", maxSplits: 1)
    guard
      fields.count == 2,
      let number = Int(fields[1].prefix { $0 != ":" })
    else { return nil }
    return .init(path: relativePath(String(fields[0])), line: number)
  }

  private func relativePath(_ path: String) -> String {
    String(path.trimmingPrefix("\(root.path)/"))
  }

  struct Match: Sendable {
    let path: String
    let line: Int
  }

  struct SearchFailure: Error {}
}
