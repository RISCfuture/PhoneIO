import Testing
import XCUIAutomation

/// The settings sheet.
struct SettingsScreen: Screen {
  let app: XCUIApplication

  var landmark: XCUIElement { unpairButton }
  var confirmUnpairButton: XCUIElement { element("confirm-unpair") }

  private var unpairButton: XCUIElement { element("unpair") }

  /// Asks to unpair, which brings up a question first.
  func unpair() async throws {
    try await tap(unpairButton)
  }

  func confirmUnpairing() async throws -> PairingScreen {
    try await tap(confirmUnpairButton)
    return try await arrive(at: PairingScreen.self)
  }
}
