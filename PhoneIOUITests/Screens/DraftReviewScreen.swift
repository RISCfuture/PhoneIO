import Testing
import XCUIAutomation

/// The sheet with the whole of an instruction too long for its card.
struct DraftReviewScreen: Screen {
  let app: XCUIApplication

  var landmark: XCUIElement { text }
  var text: XCUIElement { element("full-draft-text") }

  func sendDraft() async throws {
    try await tap(element("send-draft"))
  }
}
