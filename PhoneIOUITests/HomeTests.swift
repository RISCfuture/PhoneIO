import Testing
import XCUIAutomation
import XCUITestKit

@MainActor
@Suite(.terminatesApp)
struct `Watching the sessions` {
  @Test
  func `brings the sessions up to date once the Mac is back`() async {
    let home = await ScriptedLaunch.paired(mac: .returning)
    await home.lastSeenHeading.assertExists()

    // The link misses one attempt before it gets through, which takes several seconds.
    await home.lastSeenHeading.assertHidden(timeout: 20)
    #expect(home.session("Website").label.contains("Waiting"))
  }

  @Test
  func `says when notifications are off and offers to turn them on`() async {
    let home = await ScriptedLaunch.paired(areNotificationsDenied: true)
    await home.notificationsNotice.assertExists()
    await home.notificationSettingsButton.assertExists()
  }
}
