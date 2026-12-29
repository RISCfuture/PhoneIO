import PhoneIOHelperKit
import SwiftUI

extension SettingsTab {
  /// The topic the tab’s help button opens.
  var helpAnchor: HelpAnchor {
    switch self {
      case .general: .generalSettings
      case .projects: .projects
      case .ringing: .ringing
      case .calls: .calls
      case .updates: .updates
    }
  }
}

/// The Settings window. Every change applies as it is made.
struct SettingsView: View {
  private static let width: CGFloat = 560

  let model: HelperModel

  @AppStorage(SettingsTab.storageKey, store: LaunchEnvironment.defaults)
  private var tab = SettingsTab.general

  var body: some View {
    @Bindable var preferences = model.preferences
    TabView(selection: $tab) {
      Tab("General", systemImage: "gearshape", value: SettingsTab.general) {
        GeneralView(loginItem: model.loginItem, commandLineTool: model.commandLineTool)
      }
      Tab("Projects", systemImage: "folder", value: SettingsTab.projects) {
        ProjectsView(model: preferences)
      }
      Tab("Ringing", systemImage: "bell", value: SettingsTab.ringing) {
        RingingView(model: preferences)
      }
      Tab("Calls", systemImage: "phone", value: SettingsTab.calls) {
        CallsView(model: preferences, setup: model.setup)
      }
      Tab("Updates", systemImage: "arrow.triangle.2.circlepath", value: SettingsTab.updates) {
        UpdatesView(updates: model.updates)
      }
    }
    .frame(width: Self.width)
    .safeAreaInset(edge: .bottom, alignment: .trailing) {
      HelpTopicLink(anchor: tab.helpAnchor)
        .padding([.trailing, .bottom], Rhythm.margin)
    }
    .failureAlert($preferences.failure)
  }
}

extension View {
  /// Styles a form as a Settings pane, as tall as what it holds up to what a small display has room
  /// for, past which it scrolls.
  func settingsPane() -> some View {
    CappedHeight(limit: CappedHeight.settingsPaneLimit) {
      formStyle(.grouped)
    }
    .clipped()
  }
}

#Preview {
  SettingsView(model: PreviewHelper.helperModel())
}
