import Foundation

@testable import PhoneIOHelperKit

/// A throwaway home for an installation: a mod to copy, and the two configuration files.
struct InstallationSandbox {
  let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

  var paths: HelperPaths { .init(directory: root.appending(path: "phoneio")) }

  var targets: Installer.Targets {
    .init(
      claudeSettings: root.appending(path: "claude/settings.json"),
      codexHooks: root.appending(path: "codex/hooks.json")
    )
  }

  var installer: Installer { .init(modSource: modSource, paths: paths, targets: targets) }

  private var modSource: URL { root.appending(path: "source-mod") }

  init() {
    let manifest = modSource.appending(path: ".claude-plugin/plugin.json")
    try? FileManager.default.createDirectory(
      at: manifest.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    try? Data("{}".utf8).write(to: manifest)
  }

  func write(claudeSettings: String, codexHooks: String) throws {
    try write(claudeSettings, to: targets.claudeSettings)
    try write(codexHooks, to: targets.codexHooks)
  }

  /// Makes the settings file a link to a file elsewhere, as a dotfiles checkout does.
  func linkClaudeSettings(to contents: String) throws -> URL {
    let real = root.appending(path: "dotfiles/settings.json")
    try write(contents, to: real)
    try FileManager.default.createDirectory(
      at: targets.claudeSettings.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    try FileManager.default.createSymbolicLink(at: targets.claudeSettings, withDestinationURL: real)
    return real
  }

  func claudeSettings() throws -> String {
    try String(contentsOf: targets.claudeSettings, encoding: .utf8)
  }

  func codexHooks() throws -> String {
    try String(contentsOf: targets.codexHooks, encoding: .utf8)
  }

  func pluginFolders() throws -> [String] {
    let settings = try JSONDecoder().decode(ClaudeSettings.self, from: Data(claudeSettings().utf8))
    return settings.env.folders.split(separator: ":").map(String.init)
  }

  func commands(forCodexEvent event: String) throws -> [String] {
    let hooks = try JSONDecoder().decode(CodexHooks.self, from: Data(codexHooks().utf8))
    return (hooks.hooks[event] ?? []).flatMap(\.hooks).map(\.command)
  }

  private func write(_ contents: String, to file: URL) throws {
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    try contents.write(to: file, atomically: true, encoding: .utf8)
  }

  private struct ClaudeSettings: Decodable {
    let env: Environment

    struct Environment: Decodable {
      let folders: String

      enum CodingKeys: String, CodingKey {
        case folders = "CLAUDE_CODE_PLUGIN_DIRS"
      }
    }
  }

  private struct CodexHooks: Decodable {
    let hooks: [String: [Group]]

    struct Group: Decodable {
      let hooks: [Hook]
    }

    struct Hook: Decodable {
      let command: String
    }
  }
}
