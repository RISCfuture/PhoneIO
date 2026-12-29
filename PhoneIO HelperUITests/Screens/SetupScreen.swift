import Foundation
import Testing
import XCUIAutomation
import XCUITestKit

/// The setup window.
@MainActor
struct SetupScreen {
  let app: XCUIApplication

  var window: XCUIElement { app.windows["Set Up PhoneIO"] }

  /// Fails the test unless a step, as `SetupStep` names it, is marked done or not done.
  func assertStep(
    _ step: String,
    isDone: Bool,
    sourceLocation: SourceLocation = #_sourceLocation
  ) async {
    let status = app.descendant(id: "stepStatus-\(step)")
    await status.assertExists(sourceLocation: sourceLocation)
    let label = isDone ? "Done" : "Not done"
    #expect(
      await status.waitFor(NSPredicate(format: "value == %@", label)),
      "\(step) is not marked “\(label)”",
      sourceLocation: sourceLocation
    )
  }

  /// Asks, under Manage on the first step, to uninstall the mod and hooks, and cancels the sheet
  /// that shows what that would change.
  @discardableResult
  func reviewAndCancelUninstall() async -> Self {
    await app.descendant(id: "manageAgentsButton").assertExists().click()
    // SwiftUI does not carry the identifier onto the menu's item, so either name will do.
    let names = NSPredicate(
      format: "identifier == %@ OR title == %@",
      "uninstallButton",
      "Uninstall…"
    )
    await app.menuItems.matching(names).firstMatch.assertExists().click()
    let cancelButton = await app.descendant(id: "cancelChangesButton").assertExists()
    cancelButton.click()
    await cancelButton.assertHidden()
    return self
  }

  /// Presses Return, which takes the next step that is not done.
  @discardableResult
  func pressReturn() -> Self {
    app.typeKey(.return, modifierFlags: [])
    return self
  }

  /// Types a key into the OpenAI key sheet and saves it with Return.
  @discardableResult
  func saveOpenAIKey(_ key: String) async -> Self {
    let field = await app.descendant(id: "openAIKeyField").assertExists()
    field.click()
    field.typeText(key)
    pressReturn()
    await field.assertHidden()
    return self
  }
}
