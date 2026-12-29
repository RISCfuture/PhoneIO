import Testing
import XCUIAutomation
import XCUITestKit

@MainActor
@Suite(.terminatesApp)
struct `Pairing with a Mac` {
  @Test
  func `starts a new install on the pairing screen`() async {
    let pairing = await ScriptedLaunch.unpaired()
    await pairing.cameraAppInstruction.assertExists()
  }

  @Test
  func `unpairs only once the person confirms`() async throws {
    let settings = try await ScriptedLaunch.paired().openSettings()

    try await settings.unpair()
    await settings.confirmUnpairButton.assertExists()

    _ = try await settings.confirmUnpairing()
  }
}
