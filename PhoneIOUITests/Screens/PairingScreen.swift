import XCUIAutomation

/// The first-run screen, which leads to pairing with a Mac.
struct PairingScreen: Screen {
  let app: XCUIApplication

  var landmark: XCUIElement { element("welcome-title") }

  /// What to do on a device that can’t scan a code itself, as the Simulator can’t.
  var cameraAppInstruction: XCUIElement { element("camera-app-instruction") }
}
