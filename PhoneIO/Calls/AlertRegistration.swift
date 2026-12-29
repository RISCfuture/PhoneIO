import PhoneIOCore
import UIKit
import UserNotifications

/// Asks to show the helper's notifications and acts on the person's taps on them.
final class AlertRegistration: NSObject, UNUserNotificationCenterDelegate {
  private static let callBackAction = "call-back"

  private static var callBackCategory: UNNotificationCategory {
    UNNotificationCategory(
      identifier: PhoneRegistration.Alert.callBackCategory,
      actions: [
        UNNotificationAction(
          identifier: callBackAction,
          title: String(localized: "Call Back"),
          options: [.foreground]
        )
      ],
      intentIdentifiers: []
    )
  }

  /// Called when the person asks, from a notification, to be connected to the agent about the
  /// session the notification names.
  var onCallBack: (SessionKey?) -> Void = { _ in }

  private var center: UNUserNotificationCenter { .current() }

  /// Whether the person has kept the app from showing notifications.
  static func isDenied() async -> Bool {
    await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
  }

  /// Takes the person’s taps from launch on.
  func start() {
    center.delegate = self
    center.setNotificationCategories([Self.callBackCategory])
  }

  /// Requests the device token the helper sends notifications to.
  func register() {
    UIApplication.shared.registerForRemoteNotifications()
  }

  /// Gives up the device token and clears what the helper has sent.
  func unregister() {
    UIApplication.shared.unregisterForRemoteNotifications()
    center.removeAllDeliveredNotifications()
  }

  /// Asks to show notifications, unless the person has already answered.
  func requestPermission() async {
    _ = try? await center.requestAuthorization(options: [.alert, .sound])
  }

  nonisolated func userNotificationCenter(
    _: UNUserNotificationCenter,
    willPresent _: UNNotification,
    withCompletionHandler completionHandler:
      @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .sound])
  }

  /// Answers on the main thread, where UIKit takes the app's snapshot as the handler is called.
  nonisolated func userNotificationCenter(
    _: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let content = response.notification.request.content
    let session = (content.userInfo[PhoneRegistration.Alert.sessionField] as? String)
      .flatMap(SessionKey.init)
    let action = response.actionIdentifier
    let category = content.categoryIdentifier
    nonisolated(unsafe) let finish = completionHandler
    Task { @MainActor in
      respond(to: action, in: category, about: session)
      unsafe finish()
    }
  }

  private func respond(to action: String, in category: String, about session: SessionKey?) {
    guard category == PhoneRegistration.Alert.callBackCategory,
      [Self.callBackAction, UNNotificationDefaultActionIdentifier].contains(action)
    else { return }
    onCallBack(session)
  }
}
