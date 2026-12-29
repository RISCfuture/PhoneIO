import ArgumentParser
import Foundation
import PhoneIOCore
import PhoneIOHelperKit

struct Doctor: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Checks that the helper, the mod and the hooks are in place."
  )

  @OptionGroup var source: ModSourceOptions

  func run() async throws {
    let installation = try await source.installer.status()
    let setup = try? await HelperClient().setupStatus()
    let checks = [
      Check(
        name: String(localized: "PhoneIO Helper is running"),
        passes: await HelperClient().isHelperRunning
      ),
      Check(
        name: String(localized: "The Claude Code mod is copied into place"),
        passes: installation.isModCopied
      ),
      Check(
        name: String(localized: "Claude Code’s settings load the mod"),
        passes: installation.isModRegistered
      ),
      Check(
        name: String(localized: "Codex’s hooks report to the helper"),
        passes: installation.areCodexHooksPresent
      ),
      Check(
        name: String(localized: "The helper holds an OpenAI key"),
        passes: setup?.storedSecrets.contains(.openAIKey) ?? false
      ),
      Check(
        name: String(localized: "The helper has a way to ring: a relay, or a push key of its own"),
        passes: setup?.relay != nil || setup?.storedSecrets.contains(.pushKey) ?? false
      ),
      Check(
        name: String(localized: "A phone is paired and registered for calls"),
        passes: setup?.canRingPhone ?? false
      )
    ]
    for check in checks {
      print("\(check.passes ? "✓" : "✗") \(check.name)")
    }
    if let setup { print(linkRoute(in: setup)) }
    guard checks.allSatisfy(\.passes) else { throw ExitCode.failure }
  }

  private func linkRoute(in setup: SetupStatus) -> String {
    setup.directPath == nil
      ? String(localized: "The phone reaches this Mac through the relay.")
      : String(localized: "The phone reaches this Mac through Tailscale, or through the relay.")
  }

  private struct Check {
    let name: String
    let passes: Bool
  }
}
