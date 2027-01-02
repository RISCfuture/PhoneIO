public import Foundation
import Security

// periphery:ignore - thrown by the kit’s public functions, whose callers may name it
/// Why an update was not installed.
public enum UpdateError: LocalizedError, Equatable {
  /// The disk image could not be opened, for the reason given.
  case unreadableImage(String)

  /// The disk image does not hold exactly one app.
  case appMissing

  /// The running app has no signature that an update’s could be compared with.
  case unidentifiedApp

  /// The downloaded app’s signature is missing, broken or someone else’s, as the code signing
  /// status says.
  case unverified(OSStatus)

  /// The downloaded app is an earlier build than the installed one.
  case outdated

  public var errorDescription: String? {
    switch self {
      case .unverified, .unidentifiedApp:
        String(localized: "The update couldn’t be verified.", bundle: .module)
      case .unreadableImage, .appMissing, .outdated:
        String(localized: "The update couldn’t be installed.", bundle: .module)
    }
  }

  public var failureReason: String? {
    switch self {
      case .unreadableImage(let detail):
        String(localized: "The download couldn’t be opened: \(detail)", bundle: .module)
      case .appMissing:
        String(localized: "The download doesn’t hold PhoneIO Helper.", bundle: .module)
      case .unidentifiedApp:
        String(
          localized: """
            This copy of PhoneIO Helper isn’t signed by its developer, so there is nothing to \
            check the update against.
            """,
          bundle: .module
        )
      case .unverified(let status):
        String(
          localized: """
            The download isn’t signed by the developer of PhoneIO Helper, or was changed after \
            signing, so it wasn’t installed: \(Self.message(for: status))
            """,
          bundle: .module
        )
      case .outdated:
        String(
          localized: "The download is an earlier version than the one on this Mac.",
          bundle: .module
        )
    }
  }

  public var recoverySuggestion: String? {
    String(localized: "The installed version hasn’t been changed.", bundle: .module)
  }

  private static func message(for status: OSStatus) -> String {
    SecCopyErrorMessageString(status, nil) as String? ?? String(status)
  }
}
