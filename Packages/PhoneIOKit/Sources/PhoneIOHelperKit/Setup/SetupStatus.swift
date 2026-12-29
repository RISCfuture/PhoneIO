public import Foundation
public import PhoneIOCore

/// How far the helper's setup has come.
public struct SetupStatus: Codable, Sendable, Equatable {
  /// The secrets the helper holds.
  public let storedSecrets: Set<Secret>

  public let push: PushConfiguration?

  /// The relay the helper rings through; `nil` while an imported push key rings the phone.
  public let relay: URL?

  /// Whether the helper has what it takes to ring the paired phone.
  public let canRingPhone: Bool

  /// The paired phone, once it has connected.
  public let phone: PhoneRegistration?

  public let isPhoneConnected: Bool

  /// The loopback port the phone link listens on.
  public let phoneLinkPort: Int

  /// Where the phone reaches the link without a relay; `nil` when it goes through the relay.
  public let directPath: URL?
}

/// Where the helper rings from when it has no push key of its own.
struct RelayChoice: Codable, Sendable {
  /// The relay to use; when `nil`, the standard one.
  let address: URL?
}

/// A secret the CLI hands the helper to keep.
struct SecretValue: Codable, Sendable {
  let value: String
}

/// Asks for a pairing invitation.
struct PairingRequest: Codable, Sendable {
  /// Where the phone will reach the helper directly; when `nil`, wherever the helper has found.
  let endpoint: URL?
}

/// A request to ring the phone.
struct CallRequest: Codable, Sendable {
  /// The session the call is about; when `nil`, the one waiting session.
  let subject: SessionKey?
}

/// Asks for a call the helper answers itself.
struct RehearsalRequest: Codable, Sendable {
  let subject: SessionKey?
  let lines: [String]
  let isPhoneLocked: Bool
}

/// Says the person is leaving the Mac, or is back.
struct PresenceDeclaration: Codable, Sendable {
  let isLeaving: Bool
}

/// The helper's answer to a declaration, worded for the person.
struct PresenceAnswer: Codable, Sendable {
  let message: String
}

/// Opts a folder in to calls, or back out.
struct ProjectChange: Codable, Sendable {
  let folder: String
  let isShared: Bool
}

/// What became of a request to ring the phone.
public enum CallPlacement: Codable, Sendable, Equatable {
  case ringing(CallID)

  /// The call could not be placed, with the reason in words.
  case failed(String)
}

extension Error {
  /// The error in words: its description, reason and suggestion when it offers them.
  var explanation: String {
    guard let error = self as? any LocalizedError else { return localizedDescription }
    return [error.errorDescription, error.failureReason, error.recoverySuggestion]
      .compactMap(\.self)
      .joined(separator: " ")
  }
}
