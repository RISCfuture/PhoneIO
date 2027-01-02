import AppKit
import GitHubUpdateChecker
import Observation

/// The app's update checker, which finds new releases on GitHub and installs the `.dmg` each
/// one carries.
///
/// The library finds releases and presents them. Its own installer doesn't check who signed a
/// download, so ``UpdateInstallation`` downloads and installs instead, and the library's update
/// window is never given the checker, through which its Install button would reach that installer.
@Observable
final class GitHubUpdates {
  private static let owner = "RISCfuture"
  private static let repo = "PhoneIO"
  private static let diskImagePattern = #".*\.dmg$"#

  /// The checker, whose state and preferences the Updates settings observe.
  let checker: GitHubUpdateChecker

  /// The update being downloaded or installed, which the update window shows.
  private(set) var installation: UpdateInstallation?

  private let isEnabled: Bool
  private let alerts = UpdateAlertWindowController.shared

  @ObservationIgnored private var scheduler: UpdateScheduler?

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
    self.isEnabled = isEnabled
  }

  /// Starts checking on the person's chosen cadence, for as long as the app runs.
  func startAutomaticChecks() {
    guard isEnabled else { return }
    scheduler = UpdateScheduler(preferences: checker.preferences) { [weak self] in
      await self?.checkQuietly()
    }
    scheduler?.start()
  }

  /// Checks now and presents the result: the update offer, a note that the app is current, or
  /// an error.
  func checkForUpdatesAndShowUI() async {
    guard isEnabled else { return }
    NSApplication.shared.activate()
    guard installation == nil else {
      showInstallation()
      return
    }
    switch await check() {
      case .updateAvailable(let release): offer(release)
      case .noUpdateAvailable, .skippedVersion:
        alerts.showNoUpdatesAvailable(currentVersion: checker.currentVersion)
      case .error(let error): alerts.showError(error)
    }
  }

  /// Forgets the update under way, stopping its download if that is still running.
  func endInstallation() {
    installation?.discard()
    installation = nil
  }

  /// Starts the app again, as the version just installed.
  func relaunch() {
    checker.relaunchApp()
  }

  /// Brings the update window back in front of whatever covers it.
  private func showInstallation() {
    NSApplication.shared.windows.first { $0.identifier?.rawValue == HelperWindow.update.rawValue }?
      .makeKeyAndOrderFront(nil)
  }

  private func check() async -> UpdateCheckResult {
    do {
      return try await checker.checkForUpdates()
    } catch {
      return .error(.networkError(error.localizedDescription))
    }
  }

  private func checkQuietly() async {
    guard installation == nil, case .updateAvailable(let release) = await check() else { return }
    offer(release)
  }

  private func offer(_ release: GitHubRelease) {
    alerts.showUpdateAlert(
      release: release,
      currentVersion: checker.currentVersion,
      onDownload: { [weak self] in self?.download(release) },
      onSkip: { [preferences = checker.preferences] in
        if let version = release.version { preferences.skipVersion(version) }
      },
      onRemindLater: {}
    )
  }

  private func download(_ release: GitHubRelease) {
    guard let diskImage = release.asset(matching: Self.diskImagePattern) else {
      alerts.showError(.downloadFailed(String(localized: "The release has no disk image.")))
      return
    }
    alerts.dismiss()
    let installation = UpdateInstallation(of: diskImage)
    self.installation = installation
    installation.download()
  }
}
