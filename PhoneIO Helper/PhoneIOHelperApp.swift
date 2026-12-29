import PhoneIOHelperKit
import SwiftUI

@main
struct PhoneIOHelperApp: App {
  @State private var model = HelperModel()

  @AppStorage(SetupModel.finishedKey, store: LaunchEnvironment.defaults)
  private var hasFinishedSetup = false

  private var opensSetupAtLaunch: Bool { !hasFinishedSetup && !LaunchEnvironment.isIsolated }

  var body: some Scene {
    MenuBarExtra {
      HelperPanel(model: model)
    } label: {
      StatusLabel(condition: model.overview.condition)
        .modifier(OpensLaunchWindow())
        .task { await model.run() }
    }
    .menuBarExtraStyle(.window)

    Window("Set Up PhoneIO", id: HelperWindow.setup.rawValue) {
      SetupView(model: model)
        .modifier(AsksAboutCrashReports())
        .modifier(ComesForward(window: .setup))
    }
    .windowResizability(.contentSize)
    .restorationBehavior(.disabled)
    .defaultLaunchBehavior(opensSetupAtLaunch ? .presented : .suppressed)

    Window("About PhoneIO Helper", id: HelperWindow.about.rawValue) {
      AboutView()
    }
    .windowResizability(.contentSize)
    .restorationBehavior(.disabled)
    .defaultLaunchBehavior(.suppressed)

    Settings {
      SettingsView(model: model)
        .modifier(AsksAboutCrashReports())
    }

    PanelAlerts(model: model, sharing: model.sharing)

    #if DEBUG
      MenuBarStandIn(model: model)
    #endif
  }

  init() {
    guard !LaunchEnvironment.isIsolated else { return }
    CrashReporting.start()
  }
}
