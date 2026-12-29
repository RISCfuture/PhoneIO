import SwiftUI

@main
struct PhoneIOApp: App {
  @UIApplicationDelegateAdaptor private var delegate: AppDelegate

  var body: some Scene {
    WindowGroup {
      ContentView()
        .environment(delegate.model)
        .onOpenURL { delegate.model.open($0) }
    }
  }
}

/// Creates the model at launch, so a call that wakes the app in the background can ring.
final class AppDelegate: NSObject, UIApplicationDelegate {
  let model = AppModel(services: .current)

  func application(
    _: UIApplication,
    didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    CrashReporting.start()
    model.start()
    return true
  }

  func application(
    _: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    model.calls.register(alertToken: deviceToken.hexEncoded)
  }
}
