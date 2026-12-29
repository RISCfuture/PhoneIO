import AppKit
import SwiftUI

/// Puts a window in front of other apps’ windows when it appears, even when macOS does not let the
/// helper become the active app, as at launch.
struct ComesForward: ViewModifier {
  let window: HelperWindow

  func body(content: Content) -> some View {
    content.task {
      NSApplication.shared.activate()
      NSApplication.shared.windows.first { $0.identifier?.rawValue == window.rawValue }?
        .orderFrontRegardless()
    }
  }
}
