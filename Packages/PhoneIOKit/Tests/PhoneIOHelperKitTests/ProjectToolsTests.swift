import Foundation
import Testing

@testable import PhoneIOHelperKit

struct `Looking things up in a project` {
  private let fixture = ProjectFixture()

  @Test
  func `refuses a path that leaves the project`() throws {
    defer { fixture.remove() }
    try fixture.write("elsewhere", to: fixture.outside.appending(path: "notes.txt"))
    try fixture.link("escape", to: fixture.outside)

    for path in [
      "../outside/notes.txt", fixture.outside.appending(path: "notes.txt").path, "escape/notes.txt"
    ] {
      #expect(
        fixture.tools.readFile(path: path, startLine: nil, lineCount: nil)
          == "That path is outside the project."
      )
    }
    #expect(fixture.tools.listFiles(path: "escape") == "That path is outside the project.")
  }

  @Test
  func `refuses to read a sensitive file, even through a link`() throws {
    defer { fixture.remove() }
    try fixture.write("NAME=value", to: ".ENV")
    try fixture.link("notes.txt", to: fixture.root.appending(path: ".ENV"))

    for path in [".ENV", "notes.txt"] {
      #expect(
        fixture.tools.readFile(path: path, startLine: nil, lineCount: nil)
          == "That file is not shown because it may hold secrets."
      )
    }
    #expect(fixture.tools.listFiles(path: nil).contains(".ENV"))
  }

  @Test
  func `redacts secrets without shifting line numbers`() throws {
    defer { fixture.remove() }
    let apiKey = "sk-" + String(repeating: "a", count: 30)
    let password = String(repeating: "p", count: 12)
    let body = String(repeating: "Q", count: 40)
    let marker = "PRIVATE" + " KEY-----"
    try fixture.write(
      """
      use(\(apiKey))
      let password: String = "\(password)"
      -----BEGIN \(marker)
      \(body)
      -----END \(marker)
      after
      """,
      to: "config.txt"
    )

    let text = fixture.tools.readFile(path: "config.txt", startLine: 4, lineCount: nil)
    #expect(text == "4: [redacted]\n5: [redacted]\n6: after")
    let start = fixture.tools.readFile(path: "config.txt", startLine: 1, lineCount: 2)
    #expect(start == "1: use([redacted])\n2: let password: String = \"[redacted]\"")
  }

  @Test(arguments: [
    ("postgres://app:hunter2secret@db.internal/main", "postgres://app:[redacted]@db.internal/main"),
    ("redis://app:p@ss/w0rd@cache.internal:6379", "redis://app:[redacted]@cache.internal:6379"),
    ("mysql://app:pa\"ss'word@db.internal/main", "mysql://app:[redacted]@db.internal/main"),
    ("amqp://app:a\"b/c'd@e@mq.internal/main", "amqp://app:[redacted]@mq.internal/main"),
    ("See https://example.com:8080/docs for more", "See https://example.com:8080/docs for more"),
    ("Authorization: Basic dXNlcjpwYXNzd29yZA==", "Authorization: Basic [redacted]"),
    ("curl -H 'X: Bearer abcdef0123456789abcdef'", "curl -H 'X: Bearer [redacted]'"),
    ("Use Bearer authentication here", "Use Bearer authentication here"),
    ("DB_PASSWORD=p(a)ss,word;1", "DB_PASSWORD=[redacted]"),
    ("password = \"it's a long one\"", "password = \"[redacted]\""),
    ("token = makeToken(for: user)", "token = makeToken(for: user)")
  ])
  func `redacts each form a secret takes and leaves ordinary text alone`(
    _ text: String,
    _ redacted: String
  ) {
    #expect(SecretScan.redact(text) == redacted)
  }

  @Test(.enabled(if: CommandLineTools.find("rg") != nil, "ripgrep is not installed"))
  func `finds matching lines outside sensitive and ignored files`() async throws {
    defer { fixture.remove() }
    try fixture.write("first\nneedle here", to: "Sources/App.swift")
    try fixture.write("needle", to: ".env")
    try fixture.write("needle", to: "ignored.txt")
    try fixture.write("ignored.txt", to: ".gitignore")

    for glob in [nil, "*", "Sources/*.swift"] {
      let result = await fixture.tools.searchCode(pattern: "needle", glob: glob)
      #expect(result == "Sources/App.swift:2: needle here")
    }
  }

  @Test
  func `without ripgrep, finds matching lines outside sensitive files`() async throws {
    defer { fixture.remove() }
    try fixture.write("first\nneedle here", to: "Sources/App.swift")
    try fixture.write("needle", to: ".env")
    let search = CodeSearch(root: fixture.root, ripgrep: nil)

    for glob in [nil, "*", "Sources/*.swift"] {
      let matches = try await search.matches(pattern: "needle", glob: glob)
      #expect(matches.map { "\($0.path):\($0.line)" } == ["Sources/App.swift:2"])
    }
  }

  @Test
  func `cuts long output and says so`() throws {
    defer { fixture.remove() }
    try fixture.write(String(repeating: "a line of text\n", count: 1_000), to: "long.txt")

    let text = fixture.tools.readFile(path: "long.txt", startLine: nil, lineCount: 400)

    #expect(text.count == 6_000)
    #expect(text.hasSuffix("smaller lineCount.]"))
  }
}

/// A throwaway project folder, with room beside it for things that are not part of it.
private struct ProjectFixture {
  private let sandbox = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

  var root: URL { sandbox.appending(path: "project") }
  var outside: URL { sandbox.appending(path: "outside") }
  var tools: ProjectTools { .init(root: root) }

  init() {
    for folder in [root, outside] {
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
  }

  func write(_ contents: String, to path: String) throws {
    try write(contents, to: root.appending(path: path))
  }

  func write(_ contents: String, to file: URL) throws {
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    try contents.write(to: file, atomically: true, encoding: .utf8)
  }

  func link(_ path: String, to destination: URL) throws {
    try FileManager.default.createSymbolicLink(
      at: root.appending(path: path),
      withDestinationURL: destination
    )
  }

  func remove() {
    try? FileManager.default.removeItem(at: sandbox)
  }
}
