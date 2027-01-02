public import Foundation

/**
 Registers the Claude Code mod and the Codex hooks, and takes them out again.

 Nothing is written until the caller passes the changes back to ``install(_:)`` or
 ``uninstall(_:)``, so the person can read each diff first.
 */
public struct Installer: Sendable {
  private let modSource: URL
  private let paths: HelperPaths
  private let targets: Targets

  /// - Parameters:
  ///   - modSource: The folder holding the mod's `.claude-plugin` and `hooks`.
  ///   - paths: Where the helper keeps its files and its socket.
  ///   - targets: The configuration files to edit.
  public init(modSource: URL, paths: HelperPaths = .standard, targets: Targets = .standard) {
    self.modSource = modSource
    self.paths = paths
    self.targets = targets
  }

  /// The configuration files the installer edits.
  public struct Targets: Sendable {
    public static let standard = Self(
      claudeSettings: home.appending(path: ".claude/settings.json"),
      codexHooks: home.appending(path: ".codex/hooks.json")
    )

    private static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    public let claudeSettings: URL
    public let codexHooks: URL

    public init(claudeSettings: URL, codexHooks: URL) {
      self.claudeSettings = claudeSettings
      self.codexHooks = codexHooks
    }
  }

  /// What is in place of an installation.
  public struct Status: Sendable, Equatable {
    public let isModCopied: Bool
    public let isModRegistered: Bool
    public let areCodexHooksPresent: Bool
  }
}

// MARK: - Installing and removing

extension Installer {
  /// The configuration changes an installation would make; empty when everything is in place.
  public func installationChanges(
    claude: Bool = true,
    codex: Bool = true
  ) async throws -> [SettingsChange] {
    let changes = [
      claude
        ? try await claudeSettings.change(ClaudeSettingsFilter.add, arguments: modArgument) : nil,
      codex ? try await codexHooks.change(CodexHooksFilter.add, arguments: hookArguments) : nil
    ]
    return changes.compactMap(\.self)
  }

  /// The configuration changes that take an installation out.
  public func removalChanges() async throws -> [SettingsChange] {
    let changes = [
      try await claudeSettings.change(ClaudeSettingsFilter.remove, arguments: modArgument),
      try await codexHooks.change(CodexHooksFilter.remove, arguments: hookArguments)
    ]
    return changes.compactMap(\.self)
  }

  /// Copies the mod into place and writes `changes`.
  ///
  /// - Throws: ``InstallationError/changedSinceReview(_:)``, having done nothing, when a file was
  ///   edited since its change was worked out.
  public func install(_ changes: [SettingsChange]) throws {
    for change in changes { try change.checkIsCurrent() }
    try copyMod()
    for change in changes { try change.write() }
  }

  /// Writes `changes`, and deletes the copied mod and the instructions no session can now take.
  ///
  /// - Throws: ``InstallationError/changedSinceReview(_:)``, having done nothing, when a file was
  ///   edited since its change was worked out.
  public func uninstall(_ changes: [SettingsChange]) throws {
    for change in changes { try change.checkIsCurrent() }
    for change in changes { try change.write() }
    for item in [paths.installedMod, paths.drafts, paths.outbox]
    where FileManager.default.fileExists(atPath: item.path) {
      try FileManager.default.removeItem(at: item)
    }
  }

  /// Reports which parts of an installation are in place.
  public func status() async throws -> Status {
    .init(
      isModCopied: FileManager.default.fileExists(atPath: manifest(in: paths.installedMod).path),
      isModRegistered: try await claudeSettings.satisfies(
        ClaudeSettingsFilter.isRegistered,
        arguments: modArgument
      ),
      areCodexHooksPresent: try await codexHooks.satisfies(
        CodexHooksFilter.arePresent,
        arguments: hookArguments
      )
    )
  }
}

// MARK: - Pieces

extension Installer {
  private var claudeSettings: JSONFileEditor { .init(file: targets.claudeSettings) }
  private var codexHooks: JSONFileEditor { .init(file: targets.codexHooks) }

  private var modArgument: [String: String] { ["dir": abbreviated(paths.installedMod)] }

  private var hookArguments: [String: String] {
    ["cmd": CodexHooksFilter.command(socket: abbreviated(paths.socket, home: "$HOME"))]
  }

  private func manifest(in mod: URL) -> URL {
    mod.appending(path: ".claude-plugin/plugin.json")
  }

  /// Writes a path under the home folder relative to it, as `~/…` or as `home` says.
  private func abbreviated(_ url: URL, home: String = "~") -> String {
    let homePath = FileManager.default.homeDirectoryForCurrentUser.path
    guard url.path.hasPrefix(homePath + "/") else { return url.path }
    return home + url.path.dropFirst(homePath.count)
  }

  private func copyMod() throws {
    guard FileManager.default.fileExists(atPath: manifest(in: modSource).path) else {
      throw InstallationError.modMissing(modSource)
    }
    try paths.prepareDirectory()
    let files = FileManager.default
    try files.createDirectory(
      at: paths.installedMod.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    if files.fileExists(atPath: paths.installedMod.path) {
      try files.removeItem(at: paths.installedMod)
    }
    try files.copyItem(at: modSource, to: paths.installedMod)
  }
}

/// `jq` filters over Claude Code's settings, where `$dir` is the mod's folder.
private enum ClaudeSettingsFilter {
  private static let folders =
    #"((.env.CLAUDE_CODE_PLUGIN_DIRS // "") | split(":") | map(select(length > 0)))"#

  static let isRegistered = "\(folders) | index($dir) != null"

  static let add =
    #".env.CLAUDE_CODE_PLUGIN_DIRS = (\#(folders) | if index($dir) then . else . + [$dir] end | join(":"))"#

  static let remove = #"""
    if (.env // {}) | has("CLAUDE_CODE_PLUGIN_DIRS") then
      .env.CLAUDE_CODE_PLUGIN_DIRS = (\#(folders) | map(select(. != $dir)) | join(":"))
      | if .env.CLAUDE_CODE_PLUGIN_DIRS == "" then del(.env.CLAUDE_CODE_PLUGIN_DIRS) else . end
    else . end
    """#
}

/// `jq` filters over Codex's hooks file, where `$cmd` is the hook command.
private enum CodexHooksFilter {
  private static let events =
    #"["SessionStart", "UserPromptSubmit", "Stop", "Interrupt", "SessionEnd"]"#
  private static let runsCommand = #"any(.hooks[]?; .command == $cmd)"#
  private static let timeoutSeconds = 3

  static let arePresent =
    #"[\#(events)[] as $event | (.hooks[$event] // []) | any(.[]; \#(runsCommand))] | all"#

  static let add = #"""
    reduce \#(events)[] as $event (.;
      .hooks[$event] |= ((. // []) |
        if any(.[]; \#(runsCommand)) then .
        else . + [{hooks: [{type: "command", command: $cmd, timeout: \#(timeoutSeconds)}]}] end))
    """#

  static let remove = #"""
    if has("hooks") then
      .hooks |= with_entries(.value |= map(select(\#(runsCommand) | not)) | select(.value | length > 0))
    else . end
    """#

  /// The command Codex runs for each event: it posts the hook's input to the helper, unless the
  /// session is a copy the helper made to ask a question, and never fails or delays Codex when
  /// the helper is not running.
  static func command(socket: String) -> String {
    let curl = [
      "/usr/bin/curl -s -m 1 -o /dev/null -H \"Content-Type: application/json\"",
      "--unix-socket \"\(socket)\" --data-binary @- http://phoneio/codex/hooks"
    ]
    let unlessFork = "[ -n \"$\(ForkedSessionConsultant.forkMarker)\" ]"
    return "/bin/sh -c '\(unlessFork) || \(curl.joined(separator: " ")) || true'"
  }
}
