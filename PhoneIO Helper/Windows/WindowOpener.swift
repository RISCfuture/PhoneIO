import AppKit
import PhoneIOHelperKit
import SwiftUI

/// The helper's windows other than Settings.
enum HelperWindow: String {
  case setup
  case about
  case update
}

/// Opens the helper's windows in front of whatever the person was using.
///
/// The helper has no Dock icon and is seldom the active app, so a window it opened without
/// activating would come up behind the others.
struct WindowOpener: DynamicProperty {
  @Environment(\.openWindow)
  private var openWindow

  @Environment(\.openSettings)
  private var openSettingsWindow

  @AppStorage(SettingsTab.storageKey, store: LaunchEnvironment.defaults)
  private var settingsTab = SettingsTab.general

  func open(_ window: HelperWindow) {
    NSApplication.shared.activate()
    openWindow(id: window.rawValue)
  }

  /// - Parameter tab: The tab to show; when `nil`, the one shown last.
  func openSettings(_ tab: SettingsTab? = nil) {
    if let tab { settingsTab = tab }
    NSApplication.shared.activate()
    openSettingsWindow()
  }

  /// Takes the person to where a trouble is put right.
  func open(_ destination: HelperTrouble.Destination, for model: HelperModel) {
    switch destination {
      case .setup: open(.setup)
      case .pairing:
        model.setup.isPairingRequested = true
        open(.setup)
      case .settings(let tab): openSettings(tab)
    }
  }
}
