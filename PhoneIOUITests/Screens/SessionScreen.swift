import Testing
import XCUIAutomation

/// One session in full.
struct SessionScreen: Screen {
  let app: XCUIApplication

  var landmark: XCUIElement { element("session-status") }
  var message: XCUIElement { element("session-message") }

  func callAboutThis() async throws -> CallScreen {
    try await tap(element("call-agent"))
    return try await arrive(at: CallScreen.self)
  }
}
