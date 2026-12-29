import Foundation
import PhoneIOHelperKit

/// What the app reaches the rest of the Mac through, chosen once at launch.
struct LaunchServices {
  /// The services for this launch.
  static var current: Self {
    LaunchEnvironment.isIsolated ? .isolated(.current) : .live
  }

  private static var live: Self {
    .init(
      helper: .live(),
      targets: .standard,
      loginItem: LaunchAtLogin(),
      toolFolder: CommandLineToolLink.defaultFolder,
      finishedSteps: [],
      reachesOutside: true,
      script: .init()
    )
  }

  let helper: HelperServices

  /// The configuration files that installing edits.
  let targets: Installer.Targets

  let loginItem: any LoginItemRegistering

  /// The folder the command-line tool is offered for.
  let toolFolder: URL

  /// The setup steps taken to be done until they are checked.
  let finishedSteps: Set<SetupStep>

  /// Whether the app listens for the phone, posts notifications and looks for updates.
  let reachesOutside: Bool

  /// What stands in for the helper's own reports, which is nothing in a normal run.
  let script: LaunchScript

  /// Services that keep to the scenario's own home folder.
  static func isolated(_ scenario: TestScenario) -> Self {
    do {
      try scenario.prepareHome()
    } catch {
      preconditionFailure("Couldn’t prepare the test home: \(error)")
    }
    return .init(
      helper: .stubbed(for: scenario),
      targets: scenario.targets,
      loginItem: StubLoginItem(),
      toolFolder: scenario.toolFolder,
      finishedSteps: scenario.finishedSteps,
      reachesOutside: false,
      script: scenario.script
    )
  }
}
