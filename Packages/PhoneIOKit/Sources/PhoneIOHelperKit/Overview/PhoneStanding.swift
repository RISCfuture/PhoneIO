import PhoneIOCore

/// How far the phone has come on the way to taking calls.
public enum PhoneStanding: Sendable, Equatable {
  /// No phone is paired, or the one that was has let go of this Mac.
  case unpaired

  /// A phone is paired that has yet to register for calls.
  case unregistered(name: String)

  /// The helper has what it takes to ring the phone.
  case ready(name: String)
}

extension HelperSettings {
  /// How far the phone in these settings has come.
  public var phoneStanding: PhoneStanding {
    guard let phone, phone.pushToken != nil else { return .unpaired }
    return canRingPhone ? .ready(name: phone.name) : .unregistered(name: phone.name)
  }
}
