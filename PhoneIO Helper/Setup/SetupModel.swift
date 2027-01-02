import Foundation
import Observation
import PhoneIOCore
import PhoneIOHelperKit

/// Reports how far setup has come and carries out each step, the way the `phoneio` command does.
@Observable
final class SetupModel {
  /// The preference that records that every step has once been done, after which the setup
  /// window stays closed at launch.
  static let finishedKey = "hasFinishedSetup"

  /// What the person still has to do once the mod and hooks are installed.
  static let installedNotice: LocalizedStringResource =
    "New Claude Code sessions load the mod. In Codex, run `/hooks` once to trust the PhoneIO hooks."

  private static let startupPatience: Duration = .seconds(5)
  private static let startupPoll: Duration = .milliseconds(250)

  private static var bundledMod: URL {
    (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appending(path: "Mod")
  }

  /// The last thing that went wrong, until the person dismisses it.
  var failure: Failure?

  var pendingInstallation: PendingInstallation?

  /// Whether a command outside the setup window asked for its pairing sheet, until the window
  /// shows it.
  var isPairingRequested = false

  private(set) var finished: Set<SetupStep>

  private(set) var phoneName: String?

  /// Whether a phone is paired that has yet to register what it takes to ring it.
  private(set) var awaitsPhoneRegistration: Bool

  private(set) var invitation: PairingInvitation?

  /// What the person still has to do after the last step, until they dismiss it.
  var notice: LocalizedStringResource?

  private var hasChecked: Bool

  private let client: HelperClient
  private let installer: Installer

  /// How many steps are done, and which one to take next.
  var progress: SetupProgress {
    .init(finished: finished, underWay: awaitsPhoneRegistration ? [.phone] : [])
  }

  /// The progress once the setup has been checked, and `nil` before.
  var knownProgress: SetupProgress? { hasChecked ? progress : nil }

  var isPhonePaired: Bool { finished.contains(.phone) || awaitsPhoneRegistration }

  init(
    paths: HelperPaths,
    targets: Installer.Targets,
    finished: Set<SetupStep> = [],
    invitation: PairingInvitation? = nil,
    awaitsPhoneRegistration: Bool = false,
    hasChecked: Bool = false
  ) {
    client = HelperClient(paths: paths)
    installer = Installer(modSource: Self.bundledMod, paths: paths, targets: targets)
    self.finished = finished
    self.invitation = invitation
    self.awaitsPhoneRegistration = awaitsPhoneRegistration
    self.hasChecked = hasChecked
  }

  /// - Returns: Whether the step succeeded.
  @discardableResult
  private func attempt(_ step: () async throws -> Void) async -> Bool {
    do {
      try await step()
      return true
    } catch {
      failure = Failure(error)
      return false
    }
  }
}

// MARK: - Checking

extension SetupModel {
  func refresh() async {
    await attempt { try await check() }
  }

  /// Checks without troubling the person when that fails, for checks they did not ask for.
  func recheck() async {
    try? await check()
  }

  /// While the helper does not answer, the steps that only it can vouch for stand as they did.
  private func check() async throws {
    await waitForHelper()
    let installation = try await installer.status()
    mark(.agents, isDone: installation.isComplete)
    guard let setup = try? await client.setupStatus(),
      let projects = try? await client.projects()
    else { return }
    mark(.openAIKey, isDone: setup.storedSecrets.contains(.openAIKey))
    mark(.phone, isDone: setup.canRingPhone)
    mark(.projects, isDone: !projects.isEmpty)
    phoneName = setup.phone?.name
    awaitsPhoneRegistration = setup.phone?.takesCalls == true && !setup.canRingPhone
    hasChecked = true
    if progress.isComplete { LaunchEnvironment.defaults.set(true, forKey: Self.finishedKey) }
  }

  private func mark(_ step: SetupStep, isDone: Bool) {
    if isDone {
      finished.insert(step)
    } else {
      finished.remove(step)
    }
  }

  /// Gives a helper that is still starting a moment to answer, since the window can open first.
  private func waitForHelper() async {
    let deadline = ContinuousClock.now + Self.startupPatience
    while await !client.isHelperRunning, ContinuousClock.now < deadline {
      try? await Task.sleep(for: Self.startupPoll)
    }
  }
}

extension Installer.Status {
  fileprivate var isComplete: Bool { isModCopied && isModRegistered && areCodexHooksPresent }
}

// MARK: - Installing and removing

extension SetupModel {
  func prepareInstallation() async {
    await prepare(.install)
  }

  func prepareRemoval() async {
    await prepare(.uninstall)
  }

  /// Writes the changes the person has read and approved, or shows them the changes afresh when a
  /// file was edited since.
  func approve(_ installation: PendingInstallation) async {
    guard pendingInstallation?.id == installation.id else { return }
    do {
      try carryOut(installation)
      // A failure is logged by the helper, and quitting it withdraws the link again.
      if installation.kind == .uninstall { try? await client.withdrawDirectPath() }
      pendingInstallation = nil
    } catch InstallationError.changedSinceReview {
      await prepare(installation.kind, isRevised: true)
      return
    } catch {
      pendingInstallation = nil
      failure = Failure(error)
    }
    await refresh()
  }

  private func prepare(_ kind: PendingInstallation.Kind, isRevised: Bool = false) async {
    let isPrepared = await attempt {
      let changes =
        switch kind {
          case .install: try await installer.installationChanges()
          case .uninstall: try await installer.removalChanges()
        }
      pendingInstallation = .init(kind: kind, changes: changes, isRevised: isRevised)
    }
    if !isPrepared { pendingInstallation = nil }
  }

  private func carryOut(_ installation: PendingInstallation) throws {
    switch installation.kind {
      case .install:
        try installer.install(installation.changes)
        notice = Self.installedNotice
      case .uninstall:
        try installer.uninstall(installation.changes)
        notice = nil
    }
  }

  /// Installs into the test home, where there is no configuration of the person’s to approve
  /// changes to.
  func installInTestHome() async {
    precondition(LaunchEnvironment.isIsolated)
    await attempt { try installer.install(try await installer.installationChanges()) }
    await refresh()
  }
}

// MARK: - Keys

extension SetupModel {
  /// - Returns: Whether the helper took the key.
  func storeOpenAIKey(_ key: String) async -> Bool {
    let isStored = await attempt { try await client.store(key, as: .openAIKey) }
    await refresh()
    return isStored
  }

  /// - Returns: Whether the helper took the key.
  func storePushKey(file: URL, configuration: PushConfiguration) async -> Bool {
    let isStored = await attempt {
      try await client.store(try String(contentsOf: file, encoding: .utf8), as: .pushKey)
      try await client.configurePush(configuration)
    }
    await refresh()
    return isStored
  }

  /// Drops the push key’s configuration, so that the phone rings through PhoneIO’s relay.
  func ringThroughRelay() async throws {
    try await client.ringThroughRelay()
    await recheck()
  }
}

// MARK: - Pairing

extension SetupModel {
  func showPairingCode() async {
    await attempt {
      invitation = try await client.invitation()
    }
    await refresh()
  }

  /// Puts the pairing code away; the phone that scanned it stays paired.
  func hidePairingCode() {
    invitation = nil
  }

  func unpair() async {
    await attempt {
      try await client.unpair()
      invitation = nil
    }
    await refresh()
  }
}
