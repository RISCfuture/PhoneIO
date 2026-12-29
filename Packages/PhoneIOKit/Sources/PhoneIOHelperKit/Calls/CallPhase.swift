public import PhoneIOCore

/// Where the helper stands with calls, for showing at a glance.
public enum CallPhase: Sendable, Equatable {
  case idle

  /// The phone is ringing; `about` is the session the call was placed about, if any.
  case ringing(about: SessionKey?)

  /// The call was answered and goes on.
  case underWay(about: SessionKey?)

  /// The latest call could not be placed or connected, with the reason in words.
  case failed(String)
}
