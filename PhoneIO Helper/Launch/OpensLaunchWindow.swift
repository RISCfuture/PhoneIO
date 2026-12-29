import SwiftUI

/// Opens the window a UI test's launch asks for.
struct OpensLaunchWindow: ViewModifier {
  private let windows = WindowOpener()

  func body(content: Content) -> some View {
    content.task {
      guard LaunchEnvironment.isUITesting else { return }
      let scenario = TestScenario.current
      if let window = scenario.openWindow { windows.open(window) }
      if let tab = scenario.openSettingsTab { windows.openSettings(tab) }
    }
  }
}
