import Foundation

/// Edits a JSON file with `jq`, which keeps the order of the keys it does not touch.
struct JSONFileEditor: Sendable {
  private static let jq = URL(filePath: "/usr/bin/jq")
  private static let diff = URL(filePath: "/usr/bin/diff")
  private static let diffFoundDifferences: Int32 = 1
  private static let emptyDocument = "{}\n"

  let file: URL

  /// Whether `filter` answers `true` for the file as it stands.
  func satisfies(_ filter: String, arguments: [String: String] = [:]) async throws -> Bool {
    try await run(filter, on: try file.settingsContents(), arguments: arguments)
      .trimmingCharacters(in: .whitespacesAndNewlines) == "true"
  }

  /// The change `filter` would make, or `nil` when it leaves the file as it is.
  func change(_ filter: String, arguments: [String: String] = [:]) async throws -> SettingsChange? {
    let original = try file.settingsContents()
    let edited = try await run(filter, on: original, arguments: arguments)
    guard edited != original else { return nil }
    return .init(
      file: file,
      diff: try await diff(from: original, to: edited),
      original: original,
      contents: edited
    )
  }

  private func run(
    _ filter: String,
    on original: String?,
    arguments: [String: String]
  ) async throws -> String {
    try await withCopy(of: original) { input in
      let named = arguments.flatMap { ["--arg", $0.key, $0.value] }
      let output = try await ChildProcess.run(Self.jq, arguments: named + [filter, input.path])
      guard output.status == 0 else { throw InstallationError.unreadable(file, output.text) }
      return output.text
    }
  }

  private func diff(from original: String?, to edited: String) async throws -> String {
    try await withCopy(of: original) { input in
      try await withCopy(of: edited) { candidate in
        let labels = ["--label", file.path, "--label", file.path]
        let output = try await ChildProcess.run(
          Self.diff,
          arguments: ["-u"] + labels + [input.path, candidate.path]
        )
        guard output.status <= Self.diffFoundDifferences else {
          throw InstallationError.unreadable(file, output.text)
        }
        return output.text
      }
    }
  }

  /// Runs `body` with a copy of a file's contents, or of an empty document for a file that does not
  /// exist, so that every command sees the same text whatever happens to the file meanwhile.
  private func withCopy<Result>(
    of contents: String?,
    _ body: (URL) async throws -> Result
  ) async throws -> Result {
    let copy = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try (contents ?? Self.emptyDocument).write(to: copy, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: copy) }
    return try await body(copy)
  }
}

extension URL {
  /// What a configuration file holds, through any link; `nil` when there is no such file.
  func settingsContents() throws -> String? {
    guard FileManager.default.fileExists(atPath: path) else { return nil }
    do {
      return try String(contentsOf: self, encoding: .utf8)
    } catch {
      throw InstallationError.unreadable(self, error.localizedDescription)
    }
  }
}
