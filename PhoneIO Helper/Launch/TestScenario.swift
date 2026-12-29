import Foundation
import PhoneIOCore
import PhoneIOHelperKit
import PhoneIORelayProtocol

/// The state an isolated launch starts in, read from its environment.
struct TestScenario {
  private static let homePrefix = "PhoneIO-"
  private static let projectsFolder = "Projects"
  private static let phone = PhoneRegistration(
    name: "Test iPhone",
    pushToken: "00",
    relayGrant: .init(sealed: "test", expires: .distantFuture)
  )
  private static let unregisteredPhone = PhoneRegistration(
    name: phone.name,
    pushToken: phone.pushToken
  )
  private static let push = PushConfiguration(
    keyIdentifier: "TESTKEY123",
    teamIdentifier: "TESTTEAM12",
    appIdentifier: "codes.tim.PhoneIO",
    isProduction: false
  )

  /// The scenario of this launch.
  static let current = Self(environment: ProcessInfo.processInfo.environment)

  /// The folder that stands in for the person's home.
  let home: URL

  /// The setup steps already done.
  let finishedSteps: Set<SetupStep>

  /// The window to open at launch, if any.
  let openWindow: HelperWindow?

  /// The Settings tab to open at launch, if any.
  let openSettingsTab: SettingsTab?

  let isMicrophoneInUse: Bool

  /// What stands in for the helper's own reports.
  let script: LaunchScript

  /// Whether the paired phone has yet to register for calls.
  private let awaitsPhoneRegistration: Bool

  /// Whether the phone rings with an imported push key in place of the relay.
  private let hasOwnPushKey: Bool

  private let projects: [Project]

  var paths: HelperPaths { .init(directory: home.appending(path: "phoneio")) }

  var targets: Installer.Targets {
    .init(
      claudeSettings: home.appending(path: "claude/settings.json"),
      codexHooks: home.appending(path: "codex/hooks.json")
    )
  }

  var toolFolder: URL { home.appending(path: "bin", directoryHint: .isDirectory) }

  private var folders: [URL] {
    [
      home.appending(path: Self.projectsFolder),
      toolFolder,
      targets.claudeSettings.deletingLastPathComponent(),
      targets.codexHooks.deletingLastPathComponent()
    ]
  }

  var sessions: [SessionSummary] { projects.map { $0.session(in: home) } }

  var secrets: [Secret: String] {
    var secrets: [Secret: String] = [:]
    if finishedSteps.contains(.openAIKey) { secrets[.openAIKey] = "test" }
    if hasOwnPushKey { secrets[.pushKey] = "test" }
    return secrets
  }

  /// The first session's folder or, without sessions, the one that would hold them all.
  private var sharedFolder: String {
    sessions.first?.workingDirectory ?? home.appending(path: Self.projectsFolder).path
  }

  private var settings: HelperSettings {
    var settings = HelperSettings()
    if hasOwnPushKey { settings.push = Self.push }
    if awaitsPhoneRegistration {
      settings.phone = Self.unregisteredPhone
    } else if finishedSteps.contains(.phone) {
      settings.phone = Self.phone
    }
    if finishedSteps.contains(.projects) { settings.setProject(sharedFolder, isShared: true) }
    return settings
  }

  init(home: URL, finishedSteps: Set<SetupStep>) {
    self.home = home
    self.finishedSteps = finishedSteps
    projects = []
    openWindow = nil
    openSettingsTab = nil
    isMicrophoneInUse = false
    script = .init()
    awaitsPhoneRegistration = false
    hasOwnPushKey = false
  }

  private init(environment: [String: String]) {
    func list(_ variable: Variable) -> [String] {
      environment[variable.rawValue]?.split(separator: ",").map(String.init) ?? []
    }
    let name = environment[Variable.home.rawValue] ?? UUID().uuidString.prefix(8).lowercased()
    home = .temporaryDirectory.appending(
      path: Self.homePrefix + name,
      directoryHint: .isDirectory
    )
    finishedSteps = Set(list(.finishedSteps).compactMap(SetupStep.init))
    projects = list(.sessions).compactMap(Project.init)
    openWindow = environment[Variable.openWindow.rawValue].flatMap(HelperWindow.init)
    openSettingsTab = environment[Variable.openSettings.rawValue].flatMap(SettingsTab.init)
    isMicrophoneInUse = environment[Variable.isMicrophoneInUse.rawValue] != nil
    awaitsPhoneRegistration = environment[Variable.awaitsPhoneRegistration.rawValue] != nil
    hasOwnPushKey = environment[Variable.hasOwnPushKey.rawValue] != nil
    script = .init(
      call: environment[Variable.call.rawValue].flatMap(LaunchScript.Call.init),
      startFailure: environment[Variable.failsToStart.rawValue] == nil ? nil : .alreadyRunning,
      spentUSD: environment[Variable.spending.rawValue].flatMap(Double.init),
      hour: environment[Variable.isQuiet.rawValue] == nil
        ? LaunchScript.wakingHour : LaunchScript.quietHour
    )
  }

  /// Fills the home folder, unless an earlier launch of the same scenario already has.
  func prepareHome() throws {
    guard !FileManager.default.fileExists(atPath: paths.settings.path) else { return }
    try paths.prepareDirectory()
    for folder in sessions.map(\.workingDirectory) + folders.map(\.path) {
      try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    }
    try JSONEncoder().encode(settings).write(to: paths.settings)
  }

  /// The variables a launch reads.
  private enum Variable: String {
    /// Names the home folder, so that a later launch can find what an earlier one saved.
    case home = "UITEST_HOME"

    /// Setup steps, separated by commas.
    case finishedSteps = "UITEST_SETUP"

    /// Sessions as `project:status`, separated by commas.
    case sessions = "UITEST_SESSIONS"
    case openWindow = "UITEST_WINDOW"
    case openSettings = "UITEST_SETTINGS"
    case hasOwnPushKey = "UITEST_PUSH_KEY"

    /// Pairs a phone that has yet to register for calls.
    case awaitsPhoneRegistration = "UITEST_UNREGISTERED_PHONE"

    /// Where a call stands: `ringing`, `answered` or `failed`.
    case call = "UITEST_CALL"

    /// What calls have cost today, in US dollars; the daily limit is $5.
    case spending = "UITEST_SPENDING"

    /// Sets the hour of the day within the default quiet hours, rather than outside them.
    case isQuiet = "UITEST_QUIET_HOURS"
    case isMicrophoneInUse = "UITEST_MICROPHONE"

    /// Keeps the helper from starting, as when another one runs.
    case failsToStart = "UITEST_FAILS_TO_START"
  }

  /// A project with one session in it.
  private struct Project {
    private static let answer = """
      I added the sessions table and its migration.

      Should it live in **Postgres** or `SQLite`?
      """

    let name: String
    let status: SessionStatus

    init?(_ description: String) {
      let parts = description.split(separator: ":").map(String.init)
      guard parts.count == 2, let status = SessionStatus(rawValue: parts[1]) else { return nil }
      name = parts[0]
      self.status = status
    }

    func session(in home: URL) -> SessionSummary {
      .init(
        key: .init(product: .claudeCode, id: name),
        workingDirectory: home.appending(path: "\(projectsFolder)/\(name)").path,
        status: status,
        finishedTurn: status == .waiting
          ? .init(id: "turn-1", answer: Self.answer, endedAt: .now) : nil
      )
    }
  }
}
