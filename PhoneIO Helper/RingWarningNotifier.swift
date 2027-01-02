import Foundation
import PhoneIOHelperKit
import UserNotifications

/// Tells the person at the Mac that the phone is about to ring, and lets them call it off or skip
/// the wait.
final class RingWarningNotifier: NSObject {
  private static let identifier = "ring-warning"
  private static let category = "ring-warning"

  private let away: AwayMonitor
  private let reportFailure: (any Error) -> Void
  private let center = UNUserNotificationCenter.current()

  /// - Parameter reportFailure: Tells the person why a call they asked for could not be placed.
  init(away: AwayMonitor, reportFailure: @escaping (any Error) -> Void) {
    self.away = away
    self.reportFailure = reportFailure
    super.init()
    center.delegate = self
    center.setNotificationCategories([
      .init(
        identifier: Self.category,
        actions: Action.allCases.map(\.notificationAction),
        intentIdentifiers: []
      )
    ])
  }

  /// Asks to show notifications, the first time only.
  static func requestPermission() async {
    _ = try? await UNUserNotificationCenter.current()
      .requestAuthorization(options: [.alert, .sound])
  }

  /// Posts the warning, or withdraws it when there is none.
  func show(_ warning: AwayMonitor.Warning?, project: String?) async {
    guard let warning else {
      center.removeDeliveredNotifications(withIdentifiers: [Self.identifier])
      return
    }
    try? await center.add(
      UNNotificationRequest(
        identifier: Self.identifier,
        content: content(for: warning, project: project),
        trigger: nil
      )
    )
  }

  private func content(for warning: AwayMonitor.Warning, project: String?) -> UNNotificationContent
  {
    let content = UNMutableNotificationContent()
    let wait = Duration.seconds(max(0, warning.ringsAt.timeIntervalSinceNow).rounded())
      .formatted(.units(allowed: [.seconds], width: .wide))
    content.title = String(localized: "Calling your iPhone in \(wait)")
    content.body =
      if let project {
        String(
          localized:
            "A session in “\(project)” is ready for you. Use the Mac to stay here instead."
        )
      } else {
        String(localized: "A session is ready for you. Use the Mac to stay here instead.")
      }
    content.sound = .default
    content.categoryIdentifier = Self.category
    return content
  }

  private func perform(_ action: Action?) async {
    switch action {
      case .callNow: await callNow()
      case .stayHere, nil: await away.callOffWarning()
    }
  }

  private func callNow() async {
    do {
      try await away.ringWithoutWaiting()
    } catch {
      reportFailure(error)
    }
  }

  /// What the person can answer the warning with.
  nonisolated private enum Action: String, CaseIterable {
    case stayHere = "stay-here"
    case callNow = "call-now"

    var notificationAction: UNNotificationAction {
      switch self {
        case .stayHere: .init(identifier: rawValue, title: String(localized: "I’m Here"))
        case .callNow: .init(identifier: rawValue, title: String(localized: "Call Me Now"))
      }
    }
  }
}

extension RingWarningNotifier: UNUserNotificationCenterDelegate {
  nonisolated func userNotificationCenter(
    _: UNUserNotificationCenter,
    willPresent _: UNNotification,
    withCompletionHandler present: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    present([.banner, .sound])
  }

  /// Clicking the warning itself says the person is here, as its first button does.
  nonisolated func userNotificationCenter(
    _: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse
  ) async {
    await perform(Action(rawValue: response.actionIdentifier))
  }
}
