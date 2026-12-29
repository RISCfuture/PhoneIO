import Testing
import XCUIAutomation
import XCUITestKit

/// The Settings window.
@MainActor
struct SettingsScreen {
  let app: XCUIApplication

  var window: XCUIElement { app.windows[XCUIApplication.settingsWindowIdentifier] }

  // MARK: Projects

  @discardableResult
  func showProjects() async -> Self {
    await app.selectSettingsTab("Projects")
    return self
  }

  /// Shares a folder through the open panel, going to it by its path.
  @discardableResult
  func addFolder(path: String) async -> Self {
    await app.descendant(id: "addProjectButton").assertExists().click()
    let addButton = await app.descendant(id: "OKButton").assertExists("No open panel appeared")
    app.typeKey("g", modifierFlags: [.command, .shift])
    app.typeText(path)
    app.typeKey(.return, modifierFlags: [])
    await addButton.waitUntilHittable()
    addButton.click()
    await addButton.assertHidden()
    return self
  }

  /// Selects a folder's row and presses Delete.
  @discardableResult
  func deleteFolder(named name: String) async -> Self {
    await row(name).assertExists().click()
    app.typeKey(.delete, modifierFlags: [])
    return self
  }

  func assertShares(
    folder name: String,
    _ isShared: Bool,
    sourceLocation: SourceLocation = #_sourceLocation
  ) async {
    if isShared {
      await row(name).assertExists(sourceLocation: sourceLocation)
    } else {
      await row(name).assertHidden(sourceLocation: sourceLocation)
    }
  }

  private func row(_ name: String) -> XCUIElement { app.descendant(id: "project-\(name)") }

  // MARK: Ringing

  @discardableResult
  func showRinging() async -> Self {
    await app.selectSettingsTab("Ringing")
    return self
  }

  @discardableResult
  func chooseUnlockedWait(_ title: String) async -> Self {
    await app.descendant(id: "unlockedIdleStepper").assertExists().click()
    await app.menuItems[title].firstMatch.assertExists().click()
    return self
  }

  func assertUnlockedWait(
    _ title: String,
    sourceLocation: SourceLocation = #_sourceLocation
  ) async {
    let picker = await app.descendant(id: "unlockedIdleStepper")
      .assertExists(sourceLocation: sourceLocation)
    #expect(picker.value as? String == title, sourceLocation: sourceLocation)
  }

  // MARK: Calls

  @discardableResult
  func showCalls() async -> Self {
    await app.selectSettingsTab("Calls")
    return self
  }

  /// Fails the test unless the phone is shown to ring with the key of this ID.
  func assertRingsWithOwnKey(
    _ keyID: String,
    sourceLocation: SourceLocation = #_sourceLocation
  ) async {
    let detail = await app.descendant(id: "ringMethodDetail")
      .assertExists(sourceLocation: sourceLocation)
    #expect(
      await detail.waitFor(NSPredicate(format: "value CONTAINS %@", keyID)),
      "The key \(keyID) is not shown as in use",
      sourceLocation: sourceLocation
    )
  }

  @discardableResult
  func useRelay() async -> Self {
    await app.descendant(id: "useRelayButton").assertExists().click()
    await app.descendant(id: "useOwnPushKeyButton").assertExists()
    return self
  }

  /// Opens the sheet that takes a push key, and cancels it.
  @discardableResult
  func openAndCancelPushKeySheet() async -> Self {
    await app.descendant(id: "useOwnPushKeyButton").assertExists().click()
    let cancelButton = await app.descendant(id: "cancelKeyButton").assertExists()
    cancelButton.click()
    await cancelButton.assertHidden()
    return self
  }
}
