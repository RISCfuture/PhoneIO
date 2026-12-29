import Testing
import XCUIAutomation
import XCUITestKit

/// The paired Mac and its sessions.
struct HomeScreen: Screen {
  let app: XCUIApplication

  var landmark: XCUIElement { element("session-list") }
  var callButton: XCUIElement { element("call-agent") }
  var callUnavailableReason: XCUIElement { element("call-unavailable") }
  var lastSeenHeading: XCUIElement { element("last-seen") }
  var tryAgainButton: XCUIElement { element("try-again") }
  var notificationsNotice: XCUIElement { element("notice-notifications-denied") }
  var notificationSettingsButton: XCUIElement { element("open-notification-settings") }

  func session(_ project: String) -> XCUIElement {
    element("session-\(project)")
  }

  func openSession(_ project: String) async throws -> SessionScreen {
    try await tap(session(project))
    return try await arrive(at: SessionScreen.self)
  }

  func openSettings() async throws -> SettingsScreen {
    try await tap(element("settings"))
    return try await arrive(at: SettingsScreen.self)
  }
}
