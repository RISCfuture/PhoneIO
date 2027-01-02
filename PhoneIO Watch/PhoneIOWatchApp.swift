import SwiftUI
import WatchKit

@main
struct PhoneIOWatchApp: App {
  @WKApplicationDelegateAdaptor private var delegate: AppDelegate
  @Environment(\.scenePhase)
  private var scenePhase

  var body: some Scene {
    WindowGroup {
      ContentView()
        .environment(delegate.model)
    }
    .onChange(of: scenePhase, initial: true) {
      delegate.model.calls.setInUse(scenePhase == .active)
    }
  }
}

/// Creates the model at launch, so a call that wakes the app in the background can ring.
final class AppDelegate: NSObject, WKApplicationDelegate {
  let model = WatchModel()

  func applicationDidFinishLaunching() {
    model.start()
  }
}
