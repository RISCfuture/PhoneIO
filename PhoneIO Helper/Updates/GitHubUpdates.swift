import AppKit
import GitHubUpdateChecker
import Observation

/// The app's update checker, which finds new releases on GitHub and installs the `.dmg` each
/// one carries.
@Observable
final class GitHubUpdates {
  private static let owner = "RISCfuture"
  private static let repo = "PhoneIO"
  private static let diskImagePattern = #".*\.dmg$"#

  /// The checker, whose state and preferences the Updates settings observe.
  let checker: GitHubUpdateChecker

  private let isEnabled: Bool

  /// Creates the checker.
  ///
  /// - Parameters:
  ///   - preferences: Where the person's choices are kept.
  ///   - isEnabled: Whether the checker may reach GitHub.
  init(
    preferences: UpdatePreferences = UpdatePreferences(defaults: LaunchEnvironment.defaults),
    isEnabled: Bool
  ) {
    checker = GitHubUpdateChecker(owner: Self.owner, repo: Self.repo, preferences: preferences)
    checker.assetPattern = Self.diskImagePattern
    self.isEnabled = isEnabled
  }

  /// Starts checking on the person's chosen cadence, for as long as the app runs.
  func startAutomaticChecks() {
    guard isEnabled else { return }
    checker.startAutomaticChecks()
  }

  /// Checks now and presents the result: the update offer, a note that the app is current, or
  /// an error.
  func checkForUpdatesAndShowUI() async {
    guard isEnabled else { return }
    NSApplication.shared.activate()
    await checker.checkForUpdatesAndShowUI()
  }
}
