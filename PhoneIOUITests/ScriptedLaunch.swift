import XCUIAutomation
import XCUITestKit

/// Launches the app against the stand-ins described by its `LaunchOptions.Script`.
@MainActor
enum ScriptedLaunch {
  static func unpaired() async -> PairingScreen {
    await launch([:])
  }

  static func paired(
    call: Call = .drafting,
    mac: Mac = .connected,
    authentication: Authentication = .succeeds,
    areNotificationsDenied: Bool = false
  ) async -> HomeScreen {
    var environment = [
      "PHONEIO_MAC": mac.rawValue,
      "PHONEIO_CALL": call.rawValue,
      "PHONEIO_AUTHENTICATION": authentication.rawValue
    ]
    if areNotificationsDenied { environment["PHONEIO_NOTIFICATIONS"] = "denied" }
    return await launch(environment)
  }

  private static func launch<First: Screen>(_ environment: [String: String]) async -> First {
    let app = XCUIApplication()
    app.launchArguments = ["-uiTesting", "YES"]
    app.launchEnvironment = environment
    await app.launchAndWaitUntilReady { First(app: $0).landmark }
    return First(app: app)
  }

  /// How the scripted agent behaves once called.
  enum Call: String {
    case conversing
    case drafting
    case draftingRisky
    case draftingLong
    case redrafting
    case dropping
  }

  /// Whether the scripted Mac can be reached.
  enum Mac: String {
    case connected

    /// Reports its sessions, then drops out of reach for good.
    case lost

    /// Reports its sessions, drops out of reach and is back a few seconds later.
    case returning
  }

  /// Whether the scripted phone recognizes the person.
  enum Authentication: String {
    case succeeds
    case failsOnce
  }
}
