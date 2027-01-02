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

  @Test(arguments: [
    ".envrc", ".envrc.local", ".dev.vars", ".dev.vars.production", "prod.env", "config/Local.ENV",
    ".pgpass", ".npmrc", ".pypirc", "home/.netrc", "infra/terraform.tfstate",
    "infra/terraform.tfstate.backup", "infra/prod.tfvars", "infra/prod.tfvars.json",
    "certs/tls.key",
    "id_ecdsa", ".htpasswd", "kubeconfig", ".kube/config", ".docker/config.json",
    ".aws/credentials",
    "keys/my-service-account.json", "client_secret_123.json", "config/secrets.yml"
  ])
  func `refuses to read each kind of file that holds secrets`(_ path: String) throws {
    defer { fixture.remove() }
    try fixture.write("NAME=value", to: path)

    #expect(
      fixture.tools.readFile(path: path, startLine: nil, lineCount: nil)
        == "That file is not shown because it may hold secrets."
    )
  }

  @Test(arguments: [
    ".env.example", ".env.template", "prod.env.example", ".dev.vars.example", ".envrc.example",
    "Credentials.swift", "kubeconfig.go", "service_account.rb", "config.json", "app/config"
  ])
  func `reads a template or an ordinary file`(_ path: String) throws {
    defer { fixture.remove() }
    try fixture.write("NAME=value", to: path)

    #expect(fixture.tools.readFile(path: path, startLine: nil, lineCount: nil) == "1: NAME=value")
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
    (
      "\(String(repeating: "a", count: 40))://app:hunter2secret@db.internal",
      "\(String(repeating: "a", count: 40))://app:[redacted]@db.internal"
    ),
    ("Authorization: Basic dXNlcjpwYXNzd29yZA==", "Authorization: Basic [redacted]"),
    ("curl -H 'X: Bearer abcdef0123456789abcdef'", "curl -H 'X: Bearer [redacted]'"),
    ("Use Bearer authentication here", "Use Bearer authentication here"),
    ("DB_PASSWORD=p(a)ss,word;1", "DB_PASSWORD=[redacted]"),
    ("password = \"it's a long one\"", "password = \"[redacted]\""),
    ("token = makeToken(for: user)", "token = makeToken(for: user)"),
    ("DB_PASS=abc", "DB_PASS=[redacted]"),
    ("export MYSQL_PWD=x1", "export MYSQL_PWD=[redacted]"),
    ("db_passwd: abc12 # local", "db_passwd: [redacted] # local"),
    ("pwd = 'abc'", "pwd = '[redacted]'"),
    ("dbPass=abc;Timeout=30", "dbPass=[redacted];Timeout=30"),
    ("//registry.example/:_authToken=placeholder", "//registry.example/:_authToken=[redacted]"),
    ("_auth=placeholder", "_auth=[redacted]"),
    ("whsec_\(String(repeating: "a", count: 24))", "[redacted]"),
    (
      "SG.\(String(repeating: "a", count: 22)).\(String(repeating: "b", count: 43))",
      "[redacted]"
    ),
    (
      "post(https://hooks.slack.com/services/T000/B000/placeholder)",
      "post(https://hooks.slack.com/services/[redacted])"
    ),
    ("id.eyJaaaa.bbbb.cccc.next", "id.[redacted].next"),
    ("let bypass = true", "let bypass = true"),
    ("compass: north", "compass: north"),
    ("password: String,", "password: String,"),
    ("func sign(in password: String)", "func sign(in password: String)"),
    ("if password == nil {", "if password == nil {"),
    ("password = nil", "password = nil")
  ])
  func `redacts each form a secret takes and leaves ordinary text alone`(
    _ text: String,
    _ redacted: String
  ) {
    #expect(SecretScan.redact(text) == redacted)
  }

  @Test(arguments: secretLines)
  func `knows which lines redaction may change`(_ text: String) throws {
    let cue = try Regex(SecretScan.cue).ignoresCase()

    #expect(SecretScan.redact(text) != text)
    #expect(text.contains(cue))
  }

  @Test(
    .timeLimit(.minutes(1)),
    arguments: ["abc123XY", "tokentoken", "TOKENTOKEN", "eyJeyJ", "token=("]
  )
  func `redacts a very long unbroken line promptly`(_ unit: String) {
    let line = String(repeating: unit, count: 200_000 / unit.count)

    #expect(SecretScan.redact(line) == line)
  }

  @Test(.enabled(if: CommandLineTools.find("rg") != nil, "ripgrep is not installed"))
  func `finds matching lines outside sensitive and ignored files`() async throws {
    defer { fixture.remove() }
    try fixture.write("first\nneedle here", to: "Sources/App.swift")
    try fixture.write("needle", to: ".env")
    try fixture.write("needle", to: ".aws/credentials")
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

  @Test(arguments: [CommandLineTools.find("rg"), nil])
  func `answers a search from the text with secrets blanked out`(_ ripgrep: URL?) async throws {
    defer { fixture.remove() }
    try fixture.write("API_TOKEN=placeholder-value\nname = app", to: "settings.ini")
    let search = CodeSearch(root: fixture.root, ripgrep: ripgrep)

    for (pattern, expected) in [
      ("^API_TOKEN=p", []), ("placeholder", []),
      (#"^API_TOKEN=p|\[redacted"#, [1]), (#"^API_TOKEN=q|\[redacted"#, [1]),
      ("API_TOKEN|name", [1, 2])
    ] {
      let matches = try await search.matches(pattern: pattern, glob: "*.ini")
      #expect(matches.map(\.line) == expected, "\(pattern)")
      #expect(matches.allSatisfy { $0.path == "settings.ini" })
    }
  }

  @Test
  func `reports only the commits that touch the shared folder`() async throws {
    defer { fixture.remove() }
    try fixture.write("one", to: fixture.outside.appending(path: "notes.txt"))
    try fixture.write("two", to: "app.txt")
    try await fixture.commit("inside work", adding: "project")
    try await fixture.commit("outside work", adding: "outside")

    let status = await fixture.tools.gitStatus()

    #expect(status.contains("inside work"))
    #expect(!status.contains("outside work"))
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

/// One placeholder line for each form ``SecretScan`` blanks out.
private let secretLines: [String] = [
  "postgres://app:placeholder@db.internal",
  "Authorization: Basic placeholder",
  "Bearer placeholder0123456789",
  "PASSWD=placeholder",
  "client_secret: placeholder",
  "access-key = placeholder",
  "privateKey = placeholder",
  "AIza" + String(repeating: "a", count: 35),
  "sk-" + String(repeating: "a", count: 30),
  "ghp_" + String(repeating: "a", count: 20),
  "ASIA" + String(repeating: "A", count: 16),
  "rk_test_" + String(repeating: "a", count: 20),
  "xoxb-" + String(repeating: "a", count: 12),
  "eyJaaaa.bbbb.cccc",
  "-----BEGIN " + "PRIVATE" + " KEY-----",
  "DB_PASS=abc",
  "dbPass: abc",
  "MYSQL_PWD=abc",
  "passphrase = 'abc'",
  "//registry.example/:_auth=placeholder",
  "whsec_" + String(repeating: "a", count: 24),
  "SG." + String(repeating: "a", count: 22) + "." + String(repeating: "b", count: 43),
  "https://hooks.slack.com/services/T000/B000/placeholder"
]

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

  /// Commits one of the sandbox's folders to a repository that holds them both.
  func commit(_ message: String, adding folder: String) async throws {
    for arguments in [
      ["init", "--quiet"],
      ["add", folder],
      [
        "-c", "user.name=Test", "-c", "user.email=test@example.com",
        "commit", "--quiet", "--message", message
      ]
    ] {
      let output = try await ChildProcess.run(
        URL(filePath: "/usr/bin/git"),
        arguments: ["-C", sandbox.path] + arguments,
        environment: ["GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"]
      )
      try #require(output.status == 0, "\(output.text)")
    }
  }

  func remove() {
    try? FileManager.default.removeItem(at: sandbox)
  }
}
