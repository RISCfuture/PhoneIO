import Foundation

/// A person who has left the Mac, whatever the Mac senses: for trying calls while sitting at it.
struct AbsentPresence: PresenceSensing {
  /// The environment variable that, set to `away`, has the helper take the person to be away.
  private static let environmentKey = "PHONEIO_PRESENCE"

  static var isRequested: Bool {
    ProcessInfo.processInfo.environment[environmentKey] == "away"
  }

  func presence() -> Presence {
    Presence(
      isScreenLocked: true,
      isDisplayAsleep: false,
      idle: .seconds(3600),
      isMicrophoneInUse: false
    )
  }
}
