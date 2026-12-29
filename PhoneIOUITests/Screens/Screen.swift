import Testing
import XCUIAutomation
import XCUITestKit

/// One of the app’s screens, driven by accessibility identifier.
///
/// An action that leads to another screen waits for that screen and returns it, and throws when it
/// never comes, so a flow stops at its first broken step.
@MainActor
protocol Screen {
  var app: XCUIApplication { get }

  /// An element that is there exactly while the screen is.
  var landmark: XCUIElement { get }

  init(app: XCUIApplication)
}

extension Screen {
  func element(_ identifier: String) -> XCUIElement {
    app.descendant(id: identifier)
  }

  func tap(_ element: XCUIElement, sourceLocation: SourceLocation = #_sourceLocation) async throws {
    try #require(await element.wait(), "\(element) to tap", sourceLocation: sourceLocation)
    await element.coordinateTapWhenFrameStable(sourceLocation: sourceLocation)
  }

  /// The screen the app should now be moving to, once it is there.
  func arrive<Next: Screen>(
    at _: Next.Type,
    sourceLocation: SourceLocation = #_sourceLocation
  ) async throws -> Next {
    let next = Next(app: app)
    try #require(await next.landmark.wait(), "\(Next.self) appears", sourceLocation: sourceLocation)
    return next
  }
}
