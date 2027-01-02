import Foundation

/// Read-only lookups in one project folder, for the voice agent to answer questions with.
struct ProjectTools: Sendable {
  private static let git = URL(filePath: "/usr/bin/git")
  private static let maxOutputCharacters = 6_000
  private static let maxLineCharacters = 200
  private static let maxMatches = 1_000
  private static let defaultLineCount = 200
  private static let maxLineCount = 400

  private let folder: ProjectFolder

  init(root: URL) {
    folder = .init(root: root)
  }

  private static func finish(_ text: String, narrowing: String) -> String {
    let redacted = SecretScan.redact(text)
    guard redacted.count > maxOutputCharacters else { return redacted }
    let notice = "\n[Output cut. \(narrowing)]"
    return redacted.prefix(maxOutputCharacters - notice.count) + notice
  }

  private static func shortened(_ line: String) -> String {
    line.count > maxLineCharacters ? "\(line.prefix(maxLineCharacters))…" : line
  }

  /// Lines matching a regular expression, as `path:line: text`.
  func searchCode(pattern: String, glob: String?) async -> String {
    do {
      let matches = try await CodeSearch(root: folder.root).matches(pattern: pattern, glob: glob)
      let lines = await quoted(matches.prefix(Self.maxMatches))
      return Self.finish(
        lines.isEmpty ? "No matches." : lines.joined(separator: "\n"),
        narrowing: "Narrow it with a more specific pattern or a glob."
      )
    } catch {
      return "That search could not be run. Check the pattern and the glob."
    }
  }

  /// A file's lines, numbered. `startLine` is 1-based and defaults to 1; `lineCount` defaults to 200 and is capped at 400.
  func readFile(path: String, startLine: Int?, lineCount: Int?) -> String {
    let start = max(startLine ?? 1, 1)
    let count = min(max(lineCount ?? Self.defaultLineCount, 1), Self.maxLineCount)
    do {
      let lines = try folder.lines(of: path)
      guard !lines.isEmpty else { return "That file is empty." }
      guard start <= lines.count else { return "That file has only \(lines.count) lines." }
      let numbered = lines.dropFirst(start - 1)
        .prefix(count)
        .enumerated()
        .map { "\(start + $0.offset): \($0.element)" }
      return Self.finish(
        numbered.joined(separator: "\n"),
        narrowing: "Narrow it with a later startLine or a smaller lineCount."
      )
    } catch {
      return error.rawValue
    }
  }

  /// The entries of a folder (the root when `path` is nil), folders marked with a trailing slash.
  func listFiles(path: String?) -> String {
    do {
      let path = path ?? ""
      let url = try folder.resolve(path)
      guard !folder.holdsSecrets(path, resolvedTo: url) else {
        return "That folder is not shown because it may hold secrets."
      }
      guard let names = try? FileManager.default.contentsOfDirectory(atPath: url.path) else {
        return "No folder at that path."
      }
      let entries = names.sorted().map { isDirectory(url.appending(path: $0)) ? "\($0)/" : $0 }
      return Self.finish(
        entries.isEmpty ? "That folder is empty." : entries.joined(separator: "\n"),
        narrowing: "Narrow it by listing a subfolder."
      )
    } catch {
      return error.rawValue
    }
  }

  /// The branch, the changed files and the five most recent commits.
  func gitStatus() async -> String {
    do {
      let status = try await runGit(["status", "--short", "--branch", "--", "."])
      guard status.status == 0 else {
        return status.text.contains("not a git repository")
          ? "This folder is not a git repository." : "The git status could not be read."
      }
      let log = try await runGit(["log", "--oneline", "-5", "--", "."])
      return Self.finish(
        status.text + (log.status == 0 ? log.text : "No commits yet."),
        narrowing: "Narrow it by searching or listing a subfolder instead."
      )
    } catch {
      return "The git status could not be read."
    }
  }

  /// Each match with its line as the file reads once secrets are blanked out.
  @concurrent
  private func quoted(_ matches: ArraySlice<CodeSearch.Match>) async -> [String] {
    var files: [String: [String]] = [:]
    return matches.compactMap { match in
      let lines = files[match.path] ?? (try? folder.lines(of: match.path)) ?? []
      files[match.path] = lines
      guard lines.indices.contains(match.line - 1) else { return nil }
      return "\(match.path):\(match.line): \(Self.shortened(lines[match.line - 1]))"
    }
  }

  private func isDirectory(_ url: URL) -> Bool {
    (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
  }

  private func runGit(_ arguments: [String]) async throws -> ChildProcess.Output {
    try await ChildProcess.run(
      Self.git,
      arguments: ["-C", folder.root.path, "--no-optional-locks"] + arguments
    )
  }
}
