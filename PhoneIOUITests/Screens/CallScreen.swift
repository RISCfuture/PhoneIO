import Foundation
import Testing
import XCUIAutomation
import XCUITestKit

/// The call under way.
struct CallScreen: Screen {
  let app: XCUIApplication

  var landmark: XCUIElement { element("hang-up") }
  var subject: XCUIElement { element("call-subject") }
  var draftText: XCUIElement { element("draft-text") }
  var sentConfirmation: XCUIElement { element("draft-sent") }
  var notSentExplanation: XCUIElement { element("draft-not-sent") }
  var sendButton: XCUIElement { element("send-draft") }

  func caption(containing words: String) -> XCUIElement {
    app.descendants(matching: .any)
      .matching(NSPredicate(format: "label CONTAINS %@", words))
      .firstMatch
  }

  func sendDraft() async throws {
    try await tap(sendButton)
  }

  /// Taps Send until the instruction goes, for a connection that comes back at a time the screen
  /// doesn’t show.
  func sendDraftUntilSent(attempts: Int = 5) async throws {
    for _ in 1...attempts {
      try await sendDraft()
      if await sentConfirmation.wait(timeout: 3) { return }
    }
  }

  /// Opens the whole of an instruction too long for its card.
  func reviewDraft() async throws -> DraftReviewScreen {
    try await tap(element("review-draft"))
    return try await arrive(at: DraftReviewScreen.self)
  }

  func hangUp<Next: Screen>(returningTo next: Next.Type) async throws -> Next {
    try await tap(element("hang-up"))
    return try await arrive(at: next)
  }
}
