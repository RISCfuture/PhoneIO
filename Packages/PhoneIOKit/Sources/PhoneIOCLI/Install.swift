import ArgumentParser
import Foundation
import PhoneIOHelperKit

/// Where the mod to install comes from.
struct ModSourceOptions: ParsableArguments {
  /// The mod the helper app carries in its resources, beside which this command is installed.
  private static var bundledMod: URL {
    (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appending(path: "Mod")
  }

  @Option(
    name: .customLong("mod-source"),
    help: "The folder holding the Claude Code mod. Defaults to the copy inside PhoneIO Helper.",
    transform: { URL(filePath: $0) }
  )
  var modSource: URL?

  var installer: Installer {
    .init(modSource: modSource ?? Self.bundledMod)
  }
}

struct Install: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Registers the Claude Code mod and the Codex hooks."
  )

  @OptionGroup var source: ModSourceOptions

  @Flag(name: .long, help: "Leave Claude Code’s settings alone.")
  var skipClaude = false

  @Flag(name: .long, help: "Leave Codex’s hooks alone.")
  var skipCodex = false

  @Flag(name: .shortAndLong, help: "Write the changes without asking.")
  var yes = false

  func run() async throws {
    let installer = source.installer
    let changes = try await installer.installationChanges(claude: !skipClaude, codex: !skipCodex)
    guard yes || Confirmation.approves(changes) else { throw ExitCode.failure }
    try installer.install(changes)
    print(String(localized: "Installed. New Claude Code sessions load the mod."))
    if !skipCodex {
      print(String(localized: "In Codex, run /hooks once to trust the PhoneIO hooks."))
    }
  }
}

struct Uninstall: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Takes the Claude Code mod and the Codex hooks out again."
  )

  @OptionGroup var source: ModSourceOptions

  @Flag(name: .shortAndLong, help: "Write the changes without asking.")
  var yes = false

  func run() async throws {
    let installer = source.installer
    let changes = try await installer.removalChanges()
    guard yes || Confirmation.approves(changes) else { throw ExitCode.failure }
    try installer.uninstall(changes)
    await stopPublishing()
    print(String(localized: "Uninstalled."))
  }

  /// Takes the phone link off the tailnet, through the helper when it is running, since it would
  /// otherwise publish the link again.
  private func stopPublishing() async {
    do {
      let client = HelperClient()
      if await client.isHelperRunning {
        try await client.withdrawDirectPath()
      } else {
        try await Tailscale().unpublish(loopbackPort: await SettingsStore().settings.phoneLinkPort)
      }
    } catch {
      let command = "tailscale serve --https=\(Tailscale.servedPort) off"
      print(
        String(
          localized:
            "Tailscale may still be publishing the phone link. To stop it, run “\(command)”."
        )
      )
    }
  }
}

/// Shows the person what would be written and asks whether to go ahead.
enum Confirmation {
  private static let affirmatives: Set<String> = ["y", "yes"]

  static func approves(_ changes: [SettingsChange]) -> Bool {
    guard !changes.isEmpty else { return true }
    for change in changes {
      print(change.diff)
    }
    print(String(localized: "Write these changes? [y/N]"), terminator: " ")
    let answer = readLine()?.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
    return affirmatives.contains(answer)
  }
}
