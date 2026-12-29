/// When a waiting session is worth a phone call.
public struct AwayPolicy: Codable, Sendable, Equatable {
  /// How recent input must be to show the person is at the Mac. No wait with the screen unlocked
  /// is shorter, or the Mac would ring for a person it takes to be there.
  public static let atMacSeconds = 10

  /// How long a turn must have been over before the phone rings for it while the screen is locked
  /// or asleep.
  public var lockedWaitSeconds = 90

  /// How long the Mac must have gone without input while the screen is locked or asleep.
  public var lockedIdleSeconds = 60

  /// How long the Mac must have gone without input while the screen is unlocked; at least
  /// ``atMacSeconds``.
  public var unlockedIdleSeconds = 300 {
    didSet { unlockedIdleSeconds = max(unlockedIdleSeconds, Self.atMacSeconds) }
  }

  /// How long the Mac warns that it is about to ring the phone; any input in that time calls it off.
  public var warningSeconds = 20

  /// How long the Mac must have gone without input once the person has said they are leaving; at
  /// least ``atMacSeconds``.
  public var leavingIdleSeconds = 20 {
    didSet { leavingIdleSeconds = max(leavingIdleSeconds, Self.atMacSeconds) }
  }

  /// The hours of the day in which the phone never rings; `nil` to ring at any hour.
  public var quietHours: QuietHours? = .init(startHour: 22, endHour: 8)

  /// Whether the phone is told, once the person is away, of a turn that finished and asks nothing.
  public var notifiesOfFinishedWork = false

  /// Whether the person asked to be left alone: the phone neither rings nor gets a notification
  /// until they say otherwise. A call they ask for themselves still goes through.
  public var doNotDisturb = false

  public init() {}

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    func seconds(_ key: CodingKeys, default fallback: Int, atLeast floor: Int = 0) throws -> Int {
      max(try container.decodeIfPresent(Int.self, forKey: key) ?? fallback, floor)
    }
    lockedWaitSeconds = try seconds(.lockedWaitSeconds, default: lockedWaitSeconds)
    lockedIdleSeconds = try seconds(.lockedIdleSeconds, default: lockedIdleSeconds)
    unlockedIdleSeconds = try seconds(
      .unlockedIdleSeconds,
      default: unlockedIdleSeconds,
      atLeast: Self.atMacSeconds
    )
    warningSeconds = try seconds(.warningSeconds, default: warningSeconds)
    leavingIdleSeconds = try seconds(
      .leavingIdleSeconds,
      default: leavingIdleSeconds,
      atLeast: Self.atMacSeconds
    )
    notifiesOfFinishedWork =
      try container.decodeIfPresent(Bool.self, forKey: .notifiesOfFinishedWork) ?? false
    doNotDisturb = try container.decodeIfPresent(Bool.self, forKey: .doNotDisturb) ?? false
    if container.contains(.quietHours) {
      quietHours = try container.decodeIfPresent(QuietHours.self, forKey: .quietHours)
    }
  }

  /// Whether to start warning that the phone is about to ring.
  ///
  /// - Parameters:
  ///   - waited: How long ago the session's turn ended.
  ///   - presence: What the Mac can tell about whether the person is at it.
  ///   - isLeaving: Whether the person said they were leaving the Mac.
  ///   - hour: The hour of the day, from 0 to 23.
  public func verdict(waited: Duration, presence: Presence, isLeaving: Bool, hour: Int) -> Verdict {
    guard isAway(waited: waited, presence: presence, isLeaving: isLeaving) else { return .notYet }
    if doNotDisturb { return .held(.doNotDisturb) }
    if presence.isMicrophoneInUse { return .held(.microphoneInUse) }
    if quietHours?.contains(hour) == true { return .held(.quietHours) }
    return .ring
  }

  private func isAway(waited: Duration, presence: Presence, isLeaving: Bool) -> Bool {
    if isLeaving {
      return presence.isAwayFromScreen || presence.idle >= .seconds(leavingIdleSeconds)
    }
    if presence.isAwayFromScreen {
      return waited >= .seconds(lockedWaitSeconds) && presence.idle >= .seconds(lockedIdleSeconds)
    }
    return presence.idle >= .seconds(unlockedIdleSeconds)
  }

  public enum Verdict: Sendable, Equatable {
    case ring

    /// The person may still be at the Mac.
    case notYet

    /// The person is away, but this is no time to ring.
    case held(Hold)
  }

  public enum Hold: Sendable {
    case microphoneInUse
    case quietHours

    /// The person asked to be left alone.
    case doNotDisturb

    /// No phone is paired, or it has not registered for calls.
    case noPhone

    /// The phone is ringing or on a call already.
    case callInProgress

    /// Today's calls have cost as much as they may.
    case spendingLimitReached
  }
}

/// A stretch of the day, which may run past midnight.
public struct QuietHours: Codable, Sendable, Equatable {
  /// The first quiet hour, from 0 to 23.
  public var startHour: Int

  /// The first hour that is no longer quiet.
  public var endHour: Int

  public init(startHour: Int, endHour: Int) {
    self.startHour = startHour
    self.endHour = endHour
  }

  public func contains(_ hour: Int) -> Bool {
    startHour <= endHour
      ? (startHour..<endHour).contains(hour)
      : hour >= startHour || hour < endHour
  }
}
