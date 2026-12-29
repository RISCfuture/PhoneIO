#if DEBUG
  import PhoneIOHelperKit
  import SwiftUI

  /// The helper's menu bar item and its panel in a window, for UI tests: macOS tucks menu bar items
  /// away when the menu bar is full, and an item it has tucked away cannot be found or clicked.
  struct MenuBarStandIn: Scene {
    static let identifier = "menuBarStandIn"

    let model: HelperModel

    var body: some Scene {
      Window("Menu Bar", id: "\(Self.identifier)Window") {
        VStack(spacing: 0) {
          StatusLabel(condition: model.overview.condition)
            .accessibilityElement()
            .accessibilityLabel(Text(model.overview.condition.summary))
            .accessibilityIdentifier(Self.identifier)
            .padding()
          HelperPanel(model: model)
        }
      }
      .windowResizability(.contentSize)
      // Kept in a corner and above the helper's other windows, so none of them covers the panel
      // or is covered by it.
      .windowLevel(.floating)
      .defaultPosition(.topLeading)
      .restorationBehavior(.disabled)
      .defaultLaunchBehavior(LaunchEnvironment.isUITesting ? .presented : .suppressed)
    }
  }
#endif
