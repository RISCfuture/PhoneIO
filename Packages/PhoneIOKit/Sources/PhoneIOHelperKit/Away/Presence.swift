/// What the Mac can tell about whether the person is at it.
public struct Presence: Codable, Sendable, Equatable {
  public var isScreenLocked: Bool
  public var isDisplayAsleep: Bool

  /// How long ago the keyboard, mouse or trackpad was last used.
  public var idle: Duration

  /// Whether an app is recording from the microphone, as in a meeting.
  public var isMicrophoneInUse: Bool

  /// Whether the person cannot be looking at the screen.
  public var isAwayFromScreen: Bool { isScreenLocked || isDisplayAsleep }

  public init(isScreenLocked: Bool, isDisplayAsleep: Bool, idle: Duration, isMicrophoneInUse: Bool)
  {
    self.isScreenLocked = isScreenLocked
    self.isDisplayAsleep = isDisplayAsleep
    self.idle = idle
    self.isMicrophoneInUse = isMicrophoneInUse
  }
}

/// Reads the person's presence at the Mac.
public protocol PresenceSensing: Sendable {
  func presence() async -> Presence
}
