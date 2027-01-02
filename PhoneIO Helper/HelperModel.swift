import AppKit
import Observation
import PhoneIOCore
import PhoneIOHelperKit

/// Runs the helper and mirrors what it knows for the panel.
@Observable
final class HelperModel {
  private static let checkInterval: Duration = .seconds(120)

  private(set) var sessions: [SessionSummary] = []

  private(set) var call = CallPhase.idle

  /// Whether the person said they were leaving the Mac.
  private(set) var isLeaving = false

  /// What the helper sees of the person, as of the last look.
  private(set) var presence: Presence?

  /// The hour of the day as of when `presence` was read.
  private var hour: Int

  /// What calls have cost today, as of the last look.
  private(set) var spending: SpendingSummary?

  /// When the panel's facts were last read, which is what the sessions' waits are counted to.
  private(set) var lookedAt = Date.now

  /// Why the server is not running, when it could not start or stopped.
  private(set) var serverFailure: Failure?

  /// The last command that went wrong, until the person dismisses it.
  var failure: Failure?

  let setup: SetupModel
  let preferences: PreferencesModel

  /// Shares the folders of sessions from the panel.
  let sharing: FolderSharing
  let updates: GitHubUpdates
  let commandLineTool: CommandLineToolModel
  let loginItem: any LoginItemRegistering

  private let services: HelperServices
  private let reachesOutside: Bool
  private let script: LaunchScript

  /// What the top of the panel and the menu bar item show.
  var overview: HelperOverview {
    .init(
      .init(
        call: call,
        stopReason: serverFailure?.reason,
        setup: setup.knownProgress,
        phone: preferences.settings.phoneStanding,
        quietHours: preferences.settings.away.quietHours,
        isNotToBeDisturbed: preferences.settings.away.doNotDisturb,
        hour: hour,
        isMicrophoneInUse: presence?.isMicrophoneInUse ?? false,
        isLeaving: isLeaving,
        spending: spending,
        waitingSessions: waitingSessions.count
      )
    )
  }

  var waitingSessions: [SessionSummary] { sessions.filter { $0.status == .waiting } }

  /// Whether a call could be placed now.
  var canCall: Bool {
    guard serverFailure == nil, preferences.settings.canRingPhone else { return false }
    return switch call {
      case .idle, .failed: true
      case .ringing, .underWay: false
    }
  }

  /// - Parameters:
  ///   - sessions: The sessions to show until the helper runs.
  ///   - awaitsPhoneRegistration: Whether to show a paired phone as yet to register, until setup
  ///     is checked.
  ///   - hasCheckedSetup: Whether to take the setup as checked from the start.
  init(
    _ launch: LaunchServices = .current,
    sessions: [SessionSummary] = [],
    awaitsPhoneRegistration: Bool = false,
    hasCheckedSetup: Bool = false
  ) {
    self.sessions = sessions
    services = launch.helper
    reachesOutside = launch.reachesOutside
    script = launch.script
    hour = launch.script.hourOfDay
    loginItem = launch.loginItem
    setup = SetupModel(
      paths: launch.helper.paths,
      targets: launch.targets,
      finished: launch.finishedSteps,
      awaitsPhoneRegistration: awaitsPhoneRegistration,
      hasChecked: hasCheckedSetup
    )
    preferences = PreferencesModel(store: launch.helper.settings)
    sharing = FolderSharing(preferences: preferences)
    updates = GitHubUpdates(isEnabled: launch.reachesOutside)
    commandLineTool = CommandLineToolModel(defaultFolder: launch.toolFolder)
  }

  /// Whether calls may draw on the folder a session works in.
  func shares(_ session: SessionSummary) -> Bool {
    preferences.settings.allows(folder: session.workingDirectory)
  }
}

// MARK: - Running

extension HelperModel {
  /// Takes the phone link off the tailnet as the app quits.
  func stopPublishingBeforeQuitting() {
    // A helper that never served, as when another one is running, leaves that one's link alone.
    guard serverFailure == nil else { return }
    services.directPath.withdrawBeforeExiting()
  }

  /// Serves the agents, the CLI and the phone until the task is cancelled.
  func run() async {
    updates.startAutomaticChecks()
    async let mirroring: Void = mirror()
    async let arranging: Void = arrangeScenario()
    do {
      if let failure = script.startFailure { throw failure }
      try await services.run(servesPhone: reachesOutside)
    } catch is CancellationError {
      serverFailure = nil
    } catch {
      serverFailure = Failure(error)
    }
    _ = await (mirroring, arranging)
  }

  private func mirror() async {
    async let sessions: Void = followSessions()
    async let connection: Void = followPhone()
    async let call: Void = followCalls()
    async let leaving: Void = followDepartures()
    async let settings: Void = followSettings()
    async let status: Void = refreshStatus()
    async let timedChecks: Void = checkNowAndThen()
    async let warnings: Void = warnBeforeRinging()
    _ = await (sessions, connection, call, leaving, settings, warnings)
    _ = await (status, timedChecks)
  }

  private func followSessions() async {
    for await sessions in await services.registry.updates() {
      self.sessions = sessions
      lookedAt = .now
    }
  }

  /// Follows the calls, and what they cost as each one ends.
  private func followCalls() async {
    if let call = script.call {
      self.call = call
      return
    }
    for await call in services.calls.phases() {
      self.call = call
      await refreshStatus()
    }
  }

  private func followDepartures() async {
    for await isLeaving in services.away.departures() { self.isLeaving = isLeaving }
  }

  /// Checks the setup again whenever the phone comes or goes, since pairing ends with it coming.
  private func followPhone() async {
    for await _ in services.link.connections() {
      await setup.refresh()
    }
  }

  private func followSettings() async {
    var known: HelperSettings?
    for await settings in await services.settings.updates() {
      preferences.adopt(settings)
      await refreshStatus()
      if settings.phone != nil, known?.phone == nil { allowRingWarnings() }
      if let known, known.changesSetup(from: settings) { await setup.refresh() }
      known = settings
    }
  }

  /// Checks the setup and the status from time to time, since the agents’ settings and
  /// the hour change without the helper hearing of it.
  private func checkNowAndThen() async {
    while !Task.isCancelled {
      try? await Task.sleep(for: Self.checkInterval)
      await refreshStatus()
      await setup.recheck()
    }
  }

  private func refreshStatus() async {
    lookedAt = .now
    presence = await services.away.status().presence
    hour = script.hourOfDay
    let spending = await services.calls.spending()
    self.spending = script.spending(against: spending)
  }

  /// Asks to show notifications once there is a phone to warn about, which is only asked once.
  private func allowRingWarnings() {
    guard reachesOutside else { return }
    Task { await RingWarningNotifier.requestPermission() }
  }

  private func warnBeforeRinging() async {
    guard reachesOutside else { return }
    let notifier = RingWarningNotifier(away: services.away) { [weak self] in self?.report($0) }
    for await warning in await services.away.warnings() {
      let session = sessions.first { $0.key == warning?.session }
      await notifier.show(warning, project: session?.projectName)
    }
  }

  /// Puts the helper in the state a UI test asked for.
  private func arrangeScenario() async {
    guard LaunchEnvironment.isUITesting else { return }
    if TestScenario.current.finishedSteps.contains(.agents) { await setup.installInTestHome() }
  }
}

// MARK: - Commands

extension HelperModel {
  /// Rings the phone about a session, or about the one that has waited longest.
  func callPhone(about session: SessionSummary? = nil) {
    Task { await placeCall(about: session) }
  }

  func setLeaving(_ isLeaving: Bool) {
    Task { await services.away.setLeaving(isLeaving) }
  }

  /// Reads the status and the setup afresh for the person who has just opened the panel.
  func panelOpened() {
    Task {
      await refreshStatus()
      await setup.recheck()
    }
  }

  /// Stops pointing out that the last call failed.
  func dismissFailedCall() {
    guard case .failed = call else { return }
    call = .idle
  }

  private func placeCall(about session: SessionSummary?) async {
    do {
      try await services.calls.ring(about: session?.key)
    } catch {
      report(error)
    }
  }

  /// Shows what went wrong with a command given outside the app’s windows.
  private func report(_ error: any Error) {
    NSApplication.shared.activate()
    failure = Failure(error)
  }
}

extension HelperSettings {
  /// Whether a step of the setup may stand differently under `other`.
  fileprivate func changesSetup(from other: Self) -> Bool {
    push != other.push || relayAddress != other.relayAddress || phone != other.phone
      || projects != other.projects
  }
}
