import Foundation
import PhoneIOCore
import PhoneIOHelperKit

/// Sample data for previews.
enum PreviewHelper {
  static let sessions: [SessionSummary] = [
    .init(
      key: .init(product: .claudeCode, id: "preview-claude"),
      workingDirectory: "/Users/me/Projects/Atlas",
      status: .waiting,
      finishedTurn: .init(id: "turn-1", answer: "Which database should I use?", endedAt: .now)
    ),
    .init(
      key: .init(product: .codex, id: "preview-codex"),
      workingDirectory: "/Users/me/Projects/Beacon",
      status: .working,
      finishedTurn: nil
    )
  ]

  static let invitation = PairingInvitation(
    endpoint: URL(filePath: "/preview"),
    token: "preview-token",
    macName: "Preview Mac"
  )

  static let diffs: [FileDiff] = [
    .init(
      file: URL(filePath: "/Users/me/.claude/settings.json"),
      diff: """
        @@ -1 +1,5 @@
        -{}
        +{
        +  "env": {
        +    "CLAUDE_CODE_PLUGIN_DIRS": "~/.phoneio/mods/phoneio"
        +  }
        +}
        """
    )
  ]

  static var settings: HelperSettings {
    var settings = HelperSettings()
    settings.projects = ["/Users/me/Projects/Atlas", "/Users/me/Projects/Beacon"]
    return settings
  }

  static var otherRelaySettings: HelperSettings {
    var settings = settings
    settings.relayAddress = URL(string: "https://relay.example.com")
    return settings
  }

  static var ownKeySettings: HelperSettings {
    var settings = settings
    settings.push = .init(
      keyIdentifier: "ABC123DEFG",
      teamIdentifier: "TEAM123456",
      appIdentifier: "codes.tim.PhoneIO",
      isProduction: false
    )
    return settings
  }

  /// A folder of its own, so that previews never read or write the real helper’s files.
  private static var home: URL {
    .temporaryDirectory.appending(path: "PhoneIO-\(UUID().uuidString.prefix(8))")
  }

  static func helperModel(
    finished: Set<SetupStep> = [],
    sessions: [SessionSummary] = sessions,
    awaitsPhoneRegistration: Bool = false
  ) -> HelperModel {
    .init(
      .isolated(.init(home: home, finishedSteps: finished)),
      sessions: sessions,
      awaitsPhoneRegistration: awaitsPhoneRegistration,
      hasCheckedSetup: !finished.isEmpty
    )
  }

  static func setupModel(
    finished: Set<SetupStep> = [],
    invitation: PairingInvitation? = nil,
    awaitsPhoneRegistration: Bool = false
  ) -> SetupModel {
    let scenario = TestScenario(home: home, finishedSteps: finished)
    return .init(
      paths: scenario.paths,
      targets: scenario.targets,
      finished: finished,
      invitation: invitation,
      awaitsPhoneRegistration: awaitsPhoneRegistration
    )
  }

  static func preferencesModel(_ settings: HelperSettings = .init()) -> PreferencesModel {
    .init(store: SettingsStore(paths: HelperPaths(directory: home)), settings: settings)
  }
}
