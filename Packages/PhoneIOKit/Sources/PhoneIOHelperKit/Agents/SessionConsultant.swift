import Foundation
import PhoneIOCore

/// Puts a question to a session's agent without disturbing the session.
protocol SessionConsulting: Sendable {
  /// The agent's answer, or a sentence saying why there is none.
  func ask(_ question: String, of session: SessionSummary) async -> String
}

/// Asks a copy of the session, which knows all that was said in it and leaves it untouched.
///
/// The copy runs without tools, so it can't read files the call's own lookups would refuse.
struct ForkedSessionConsultant: SessionConsulting {
  /// Marks the copy's process, so that the mod and the hooks do not report it as a session.
  static let forkMarker = "PHONEIO_FORK"

  private static let timeout: Duration = .seconds(90)
  private static let unavailable = "The session’s agent could not be asked just now."

  /// Leaves a copy of a Claude Code session with no built-in tools and no MCP servers.
  private static let claudeWithoutTools = [
    "--tools", "", "--strict-mcp-config", "--disable-slash-commands"
  ]

  /// Leaves a copy of a Codex thread with nothing that reads files or runs commands, and without
  /// the MCP servers, plugins and rules of the person's own configuration.
  private static let codexWithoutTools =
    ["--sandbox", "read-only", "--ignore-user-config", "--ignore-rules", "--web-search", "disabled"]
    + [
      "shell_tool", "unified_exec", "view_image", "apps", "plugins", "browser_use", "computer_use",
      "memories"
    ]
    .flatMap { ["--disable", $0] }
    + ["-c", "agents.enabled=false"]

  private static func framed(_ question: String) -> String {
    """
    The developer is on a phone call, away from the screen, and asks the question below. Answer it \
    in at most four plain sentences, from what you already know in this conversation. You have no \
    tools here; if the conversation does not hold the answer, say so.

    Question: \(question)
    """
  }

  func ask(_ question: String, of session: SessionSummary) async -> String {
    guard session.key.hasPlainID else { return Self.unavailable }
    let answer =
      switch session.key.product {
        case .claudeCode: await askClaude(Self.framed(question), of: session)
        case .codex: await askCodex(Self.framed(question), of: session)
      }
    return answer.map(SecretScan.redact) ?? Self.unavailable
  }

  private func askClaude(_ prompt: String, of session: SessionSummary) async -> String? {
    guard let claude = CommandLineTools.find("claude") else { return nil }
    let arguments =
      [
        "--print", prompt,
        "--resume", session.key.id, "--fork-session", "--no-session-persistence",
        "--permission-mode", "plan", "--output-format", "json"
      ] + Self.claudeWithoutTools
    guard let output = try? await run(claude, arguments, in: session, capturesErrors: false) else {
      return nil
    }
    let reply = try? JSONDecoder().decode(ClaudeReply.self, from: Data(output.text.utf8))
    return reply?.isError == false ? reply?.result : nil
  }

  private func askCodex(_ prompt: String, of session: SessionSummary) async -> String? {
    guard let codex = CommandLineTools.find("codex") else { return nil }
    let answer = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: answer) }
    let arguments =
      ["exec"] + Self.codexWithoutTools + [
        "fork", session.key.id, prompt,
        "--ephemeral", "--skip-git-repo-check", "--output-last-message", answer.path
      ]
    guard let output = try? await run(codex, arguments, in: session, capturesErrors: true),
      output.status == 0
    else { return nil }
    return try? String(contentsOf: answer, encoding: .utf8)
  }

  private func run(
    _ executable: URL,
    _ arguments: [String],
    in session: SessionSummary,
    capturesErrors: Bool
  ) async throws -> ChildProcess.Output {
    try await ChildProcess.run(
      executable,
      arguments: arguments,
      workingDirectory: URL(fileURLWithPath: session.workingDirectory),
      environment: [Self.forkMarker: "1"],
      capturesErrors: capturesErrors,
      timeout: Self.timeout
    )
  }

  /// The result Claude Code prints for a single prompt.
  private struct ClaudeReply: Decodable {
    let result: String
    let isError: Bool

    enum CodingKeys: String, CodingKey {
      case result
      case isError = "is_error"
    }
  }
}
