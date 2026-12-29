public import PhoneIOCore

/// What the away monitor sees, for the person to check why the phone did or did not ring.
public struct AwayStatus: Codable, Sendable, Equatable {
  public let presence: Presence

  /// Whether the person said they were leaving the Mac.
  public let isLeaving: Bool

  /// What the monitor makes of each waiting session in a shared project.
  public let outlooks: [SessionKey: RingOutlook]
}

/// Where a waiting session stands on the way to a phone call.
public enum RingOutlook: Sendable, Equatable {
  /// The phone rings once the warning on the Mac has run out.
  case ringing

  /// The person may still be at the Mac.
  case waitingForAbsence

  case heldByMicrophone
  case heldByQuietHours
  case heldByDoNotDisturb
  case heldByMissingPhone
  case heldByCall
  case heldBySpendingLimit

  /// The turn finished without asking anything of the person.
  case nothingAsked

  /// The phone has been rung for this turn, or could not be.
  case alreadyRung

  /// A notification went to the phone, which did not ring or was not answered.
  case notified(NotificationReason)

  init(_ verdict: AwayPolicy.Verdict) {
    self =
      switch verdict {
        case .ring: .ringing
        case .notYet: .waitingForAbsence
        case .held(.microphoneInUse): .heldByMicrophone
        case .held(.quietHours): .heldByQuietHours
        case .held(.doNotDisturb): .heldByDoNotDisturb
        case .held(.noPhone): .heldByMissingPhone
        case .held(.callInProgress): .heldByCall
        case .held(.spendingLimitReached): .heldBySpendingLimit
      }
  }
}

extension RingOutlook: Codable {}

/// Why the phone got a notification rather than a call.
public enum NotificationReason: Sendable, Equatable {
  /// The turn finished without asking anything of the person.
  case finished

  case quietHours
  case microphoneInUse
  case spendingLimitReached

  /// The call for the turn was declined or went unanswered.
  case missedCall

  /// The reason a held ring gives for a notification; `nil` when no phone could get one, or when
  /// the person is on it.
  init?(_ hold: AwayPolicy.Hold) {
    switch hold {
      case .microphoneInUse: self = .microphoneInUse
      case .quietHours: self = .quietHours
      case .spendingLimitReached: self = .spendingLimitReached
      case .noPhone, .callInProgress, .doNotDisturb: return nil
    }
  }
}

extension NotificationReason: Codable {}
