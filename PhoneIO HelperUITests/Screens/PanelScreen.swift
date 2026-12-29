import Foundation
import Testing
import XCUIAutomation
import XCUITestKit

/// The helper's panel, where every test starts. Tests find it in the window that stands in for
/// the menu bar item, which macOS hides when the menu bar is full.
@MainActor
struct PanelScreen {
  let app: XCUIApplication

  private var statusItem: XCUIElement { Self.statusItem(of: app) }

  /// The gear that holds the commands for the helper's windows.
  private var menu: XCUIElement { app.descendant(id: "panelMenu") }

  private static func statusItem(of app: XCUIApplication) -> XCUIElement {
    app.descendant(id: "menuBarStandIn")
  }

  /**
   Launches the helper in a home folder of its own.

   - Parameters:
     - home: Names the home folder. A second launch with the same name finds what the first saved.
     - setup: The setup steps already done, as `SetupStep` names them.
     - sessions: The sessions to list, each as `project:status`.
     - hasOwnPushKey: Whether an imported push key rings the phone.
   */
  static func launch(
    home: String = Self.newHome(),
    setup: [String] = [],
    sessions: [String] = [],
    hasOwnPushKey: Bool = false
  ) async -> Self {
    let app = XCUIApplication()
    app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
    app.launchArguments += ["-NSAutomaticWindowAnimationsEnabled", "NO"]
    // An argument without a value goes last, or it takes the next argument for one.
    app.launchArguments.append("-uiTesting")
    app.launchEnvironment["UITEST_HOME"] = home
    app.launchEnvironment["UITEST_SETUP"] = setup.joined(separator: ",")
    app.launchEnvironment["UITEST_SESSIONS"] = sessions.joined(separator: ",")
    if hasOwnPushKey { app.launchEnvironment["UITEST_PUSH_KEY"] = "1" }
    await app.launchAndWaitUntilReady(
      readyElement: { statusItem(of: $0) },
      foregroundTimeout: ScaledTimeouts.short
    )
    return Self(app: app)
  }

  /// A name no other launch uses, short enough for the helper's socket path.
  static func newHome() -> String {
    String(UUID().uuidString.prefix(8)).lowercased()
  }

  /// Follows the command the panel offers for what keeps calls from arriving, when that is
  /// unfinished setup.
  func finishSettingUp() async -> SetupScreen {
    await app.buttons["troubleButton"].firstMatch
      .assertExists("The panel offers no way to finish setting up.")
      .click()
    return await setupWindow()
  }

  /// Unfolds the sessions that aren't waiting for the person.
  func showOtherSessions() async {
    await app.disclosureTriangles["otherSessions"].firstMatch.assertExists().click()
  }

  /// Fails the test unless the menu bar item comes to give `cause` as what is wrong. The helper
  /// says so only once it has checked its setup.
  func assertMenuBarReports(
    _ cause: String,
    sourceLocation: SourceLocation = #_sourceLocation
  ) async {
    #expect(
      await statusItem.waitFor(NSPredicate(format: "label == %@", "PhoneIO: \(cause)")),
      "The menu bar item does not report “\(cause)”",
      sourceLocation: sourceLocation
    )
  }

  func openSettings() async -> SettingsScreen {
    let settings = SettingsScreen(app: app)
    await choose("settingsMenuItem", titled: "Settings…", opening: settings.window)
    await settings.window.assertExists("Settings did not open from the panel.")
    assertInFront()
    return settings
  }

  func openSetup() async -> SetupScreen {
    await choose("setUpMenuItem", titled: "Set Up PhoneIO…", opening: SetupScreen(app: app).window)
    return await setupWindow()
  }

  private func setupWindow() async -> SetupScreen {
    let setup = SetupScreen(app: app)
    await setup.window.assertExists("The setup window did not open from the panel.")
    assertInFront()
    return setup
  }

  func openAbout() async -> AboutScreen {
    let about = AboutScreen(app: app)
    await choose("aboutMenuItem", titled: "About PhoneIO Helper", opening: about.window)
    await about.window.assertExists("The About window did not open from the panel.")
    assertInFront()
    return about
  }

  func assertLists(
    session project: String,
    sourceLocation: SourceLocation = #_sourceLocation
  ) async {
    await app.staticText(value: project).assertExists(sourceLocation: sourceLocation)
  }

  /// Fails the test unless the helper is the active app, so that a window it opened is in front
  /// of the others and takes the keyboard.
  private func assertInFront(sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(
      app.wait(for: .runningForeground, timeout: ScaledTimeouts.element),
      "The helper opened a window without coming forward.",
      sourceLocation: sourceLocation
    )
  }

  /// Chooses the command under the gear that opens `window`. SwiftUI does not carry every
  /// identifier onto a menu's items, so either name will do.
  private func choose(
    _ identifier: String,
    titled title: String,
    opening window: XCUIElement
  ) async {
    await menu.assertExists("The panel has no menu of commands.").click()
    let names = NSPredicate(format: "identifier == %@ OR title == %@", identifier, title)
    await menu.menuItems.matching(names).firstMatch.assertExists().click()
    _ = window.waitForExistence(timeout: ScaledTimeouts.short)
  }
}
