import Foundation
import Testing

@testable import PhoneIOHelperKit

struct `Installing the mod and the hooks` {
  private static let claudeSettings = """
    {
      "model": "opus",
      "env": {
        "CLAUDE_CODE_PLUGIN_DIRS": "~/mods/caffeinate:~/mods/locks"
      }
    }

    """
  private static let codexHooks = """
    {
      "hooks": {
        "Stop": [
          {
            "hooks": [
              {
                "type": "command",
                "command": "/usr/bin/true",
                "timeout": 5
              }
            ]
          }
        ]
      }
    }

    """

  private let sandbox = InstallationSandbox()

  @Test
  func `registers the mod beside the existing ones and reports itself installed`() async throws {
    try sandbox.write(claudeSettings: Self.claudeSettings, codexHooks: Self.codexHooks)
    let installer = sandbox.installer

    let changes = try await installer.installationChanges()
    try installer.install(changes)

    let folders = try sandbox.pluginFolders()
    #expect(folders == ["~/mods/caffeinate", "~/mods/locks", sandbox.paths.installedMod.path])
    #expect(try sandbox.commands(forCodexEvent: "Stop").count == 2)
    #expect(try sandbox.commands(forCodexEvent: "SessionStart").count == 1)
    #expect(
      try await installer.status()
        == .init(isModCopied: true, isModRegistered: true, areCodexHooksPresent: true)
    )
    #expect(try await installer.installationChanges().isEmpty)
  }

  @Test
  func `uninstalling restores both files exactly`() async throws {
    try sandbox.write(claudeSettings: Self.claudeSettings, codexHooks: Self.codexHooks)
    let installer = sandbox.installer
    try installer.install(try await installer.installationChanges())

    try installer.uninstall(try await installer.removalChanges())

    #expect(try sandbox.claudeSettings() == Self.claudeSettings)
    #expect(try sandbox.codexHooks() == Self.codexHooks)
    #expect(!FileManager.default.fileExists(atPath: sandbox.paths.installedMod.path))
  }

  @Test
  func `installs where neither configuration file exists yet`() async throws {
    let installer = sandbox.installer

    try installer.install(try await installer.installationChanges())

    #expect(try sandbox.pluginFolders() == [sandbox.paths.installedMod.path])
    #expect(try sandbox.commands(forCodexEvent: "Stop").count == 1)
  }

  @Test
  func `closes an existing helper folder to other accounts`() async throws {
    let folder = sandbox.paths.directory.path
    try FileManager.default.createDirectory(
      atPath: folder,
      withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o755]
    )
    let installer = sandbox.installer

    try installer.install(try await installer.installationChanges())

    let attributes = try FileManager.default.attributesOfItem(atPath: folder)
    #expect(attributes[.posixPermissions] as? Int == 0o700)
  }

  @Test
  func `writes nothing when a file was edited after its change was reviewed`() async throws {
    try sandbox.write(claudeSettings: Self.claudeSettings, codexHooks: Self.codexHooks)
    let installer = sandbox.installer
    let reviewed = try await installer.installationChanges()
    let edited = Self.codexHooks.replacing("/usr/bin/true", with: "/usr/bin/false")
    try sandbox.write(claudeSettings: Self.claudeSettings, codexHooks: edited)

    #expect(throws: InstallationError.changedSinceReview(sandbox.targets.codexHooks)) {
      try installer.install(reviewed)
    }
    #expect(try sandbox.claudeSettings() == Self.claudeSettings)
    #expect(try sandbox.codexHooks() == edited)
    #expect(!FileManager.default.fileExists(atPath: sandbox.paths.installedMod.path))

    try installer.install(try await installer.installationChanges())
    #expect(try sandbox.commands(forCodexEvent: "Stop").first == "/usr/bin/false")
  }

  @Test
  func `writes through a linked settings file and keeps the link`() async throws {
    let linked = try sandbox.linkClaudeSettings(to: Self.claudeSettings)
    let installer = sandbox.installer

    try installer.install(try await installer.installationChanges(codex: false))

    let attributes = try FileManager.default.attributesOfItem(
      atPath: sandbox.targets.claudeSettings.path
    )
    #expect(attributes[.type] as? FileAttributeType == .typeSymbolicLink)
    #expect(
      try String(contentsOf: linked, encoding: .utf8).contains(sandbox.paths.installedMod.path)
    )
  }
}
