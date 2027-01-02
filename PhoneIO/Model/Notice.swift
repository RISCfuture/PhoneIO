import Foundation
import UIKit

/// Something the person has to put right before PhoneIO works as it should.
enum Notice: Hashable, Identifiable {
  /// The latest attempt to reach the Mac failed.
  case macUnreachable(name: String)

  /// The agent can't hear the person in a call.
  case microphoneDenied

  /// The Mac's notifications don't appear. Calls ring all the same, through the system's call
  /// interface.
  case notificationsDenied

  /// Names the kind of notice, for accessibility identifiers.
  var id: String {
    switch self {
      case .macUnreachable: "mac-unreachable"
      case .microphoneDenied: "microphone-denied"
      case .notificationsDenied: "notifications-denied"
    }
  }

  var title: String {
    switch self {
      case .macUnreachable(let name): String(localized: "Can’t Reach \(name)")
      case .microphoneDenied: String(localized: "The Agent Can’t Hear You")
      case .notificationsDenied: String(localized: "Notifications Are Off")
    }
  }

  /// What is wrong and what to do about it.
  var message: String {
    switch self {
      case .macUnreachable:
        String(
          localized: """
            Check that your Mac is awake and online, and that PhoneIO Helper is open. PhoneIO \
            keeps trying.
            """
        )
      case .microphoneDenied:
        String(localized: "PhoneIO needs the microphone for calls. Allow it in Settings.")
      case .notificationsDenied:
        String(
          localized: """
            Calls still ring, but PhoneIO can’t tell you about one that went unanswered or one it \
            held back. Allow notifications in Settings.
            """
        )
    }
  }

  /// The SF Symbol that marks the notice.
  var symbolName: String {
    switch self {
      case .macUnreachable: "exclamationmark.triangle"
      case .microphoneDenied: "mic.slash"
      case .notificationsDenied: "bell.slash"
    }
  }

  /// What the person can do about it from here, the likeliest first.
  var actions: [Action] {
    switch self {
      case .macUnreachable: [.tryAgain, .showPairedMac]
      case .microphoneDenied: [.openSettings]
      case .notificationsDenied: [.openNotificationSettings]
    }
  }

  enum Action: String, Identifiable {
    /// Try to reach the Mac now, with ``AppModel/refresh()``.
    case tryAgain = "try-again"

    /// Show the paired Mac in the app's own settings.
    case showPairedMac = "paired-mac-settings"

    /// Open the app's page in Settings.
    case openSettings = "open-settings"

    /// Open the app's notifications page in Settings.
    case openNotificationSettings = "open-notification-settings"

    /// Names the action, for accessibility identifiers.
    var id: String { rawValue }

    var title: String {
      switch self {
        case .tryAgain: String(localized: "Try Again")
        case .showPairedMac: String(localized: "Paired Mac Settings")
        case .openSettings, .openNotificationSettings: String(localized: "Open Settings")
      }
    }

    /// The page of Settings the action opens, for the ones that open one.
    var settingsPage: URL? {
      switch self {
        case .tryAgain, .showPairedMac: nil
        case .openSettings: URL(string: UIApplication.openSettingsURLString)
        case .openNotificationSettings:
          URL(string: UIApplication.openNotificationSettingsURLString)
      }
    }
  }
}
