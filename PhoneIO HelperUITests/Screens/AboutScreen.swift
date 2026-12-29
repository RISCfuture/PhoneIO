import Testing
import XCUIAutomation
import XCUITestKit

/// The About window and its acknowledgements.
@MainActor
struct AboutScreen {
  let app: XCUIApplication

  var window: XCUIElement { app.windows["About PhoneIO Helper"] }

  func assertShowsIdentityAndLinks(sourceLocation: SourceLocation = #_sourceLocation) async {
    for identifier in ["version", "website", "privacyPolicy", "sourceCode"] {
      await app.descendant(id: "about.\(identifier)").assertExists(sourceLocation: sourceLocation)
    }
  }

  @discardableResult
  func openAcknowledgements() async -> Self {
    await app.descendant(id: "about.acknowledgements").assertExists().click()
    await app.descendant(id: "about.acknowledgements.done").assertExists()
    return self
  }

  /// Closes the acknowledgements with Escape.
  func closeAcknowledgements() async {
    app.typeKey(.escape, modifierFlags: [])
    await app.descendant(id: "about.acknowledgements.done").assertHidden()
  }
}
