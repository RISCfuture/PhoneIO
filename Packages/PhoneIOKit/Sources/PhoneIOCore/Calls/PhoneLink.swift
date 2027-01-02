import CryptoKit
public import Foundation
@_exported public import PhoneIORelayProtocol

/// Identifies one call, from the push that announces it to its end.
public typealias CallID = UUID

/// Which of the person's devices is at the other end of the phone link.
public enum Handset: String, Codable, Sendable, CaseIterable {
  case phone

  /// The watch paired with the phone, which shares the phone's pairing.
  case watch

  /// The kind of device a push for the handset goes to.
  public var pushDevice: PushDevice {
    switch self {
      case .phone: .phone
      case .watch: .watch
    }
  }
}

/// How a call ended, as the phone saw it.
public enum CallEnding: String, Sendable {
  /// The person turned the incoming call down.
  case declined

  /// The person hung up after answering.
  case hungUp

  /// Nobody answered before the ring timed out.
  case unanswered

  /// A Focus or the block list kept the phone from ringing.
  case filtered

  /// The phone could not ring or could not connect the audio.
  case failed
}

extension CallEnding: Codable {}

/// Why the helper ended a call.
public enum CallCancellation: String, Sendable {
  /// The person returned to the Mac before answering.
  case returnedToMac

  /// The session that needed an answer no longer does.
  case noLongerNeeded

  /// Nobody answered before the helper gave up.
  case unanswered

  /// Another call is already under way.
  case busy

  /// The helper could not start the voice session.
  case voiceUnavailable

  /// The voice session ended on its own.
  case voiceEnded

  /// The instruction went to the session, so the call has done its job.
  case instructionSent

  /// The phone dropped off the link during the call and did not come back.
  case phoneUnreachable

  /// Today's calls have reached the spending limit set on the Mac.
  case spendingLimitReached

  /// The person answered on their other handset.
  case answeredElsewhere

  /// The person turned the call down on their other handset.
  case declinedElsewhere
}

extension CallCancellation: Codable {}

/// What identifies a phone to the helper and lets the helper ring it.
///
/// Whoever holds a phone's push tokens can have a relay grant leave to ring it for as long as the
/// tokens last, so only a helper that rings with its own push key is given them. Any other gets a
/// relay's grant, which runs out.
public struct PhoneRegistration: Codable, Sendable, Equatable {
  /// What the helper's notifications and the phone app agree on.
  public typealias Alert = PhoneAlert

  /// The phone's name, for display.
  public let name: String

  /// Tells whether two registrations are for the same tokens, without giving them away; absent
  /// until the system issues a PushKit token.
  public let tokenFingerprint: String?

  /// The PushKit token, hex-encoded; absent when withheld, and until the system issues one.
  public let pushToken: String?

  /// The token for notifications, hex-encoded; absent when withheld, and until the system issues
  /// one.
  public let alertToken: String?

  /// A relay's leave to ring this phone; absent when the phone has not asked a relay for one.
  public let relayGrant: RelayGrant?

  /// Whether the phone can take calls, given leave to ring it.
  public var takesCalls: Bool { tokenFingerprint != nil }

  /// This registration with the tokens left out.
  public var withholdingTokens: Self {
    .init(
      name: name,
      tokenFingerprint: tokenFingerprint,
      pushToken: nil,
      alertToken: nil,
      relayGrant: relayGrant
    )
  }

  public init(
    name: String,
    pushToken: String?,
    alertToken: String? = nil,
    relayGrant: RelayGrant? = nil
  ) {
    self.init(
      name: name,
      tokenFingerprint: pushToken.map { Self.fingerprint(of: $0, alertToken) },
      pushToken: pushToken,
      alertToken: alertToken,
      relayGrant: relayGrant
    )
  }

  private init(
    name: String,
    tokenFingerprint: String?,
    pushToken: String?,
    alertToken: String?,
    relayGrant: RelayGrant?
  ) {
    self.name = name
    self.tokenFingerprint = tokenFingerprint
    self.pushToken = pushToken
    self.alertToken = alertToken
    self.relayGrant = relayGrant
  }

  private static func fingerprint(of pushToken: String, _ alertToken: String?) -> String {
    Data(SHA256.hash(data: Data("\(pushToken) \(alertToken ?? "")".utf8))).base64EncodedString()
  }

  /// The same phone holding a different grant, or none.
  public func with(grant: RelayGrant?) -> Self {
    .init(
      name: name,
      tokenFingerprint: tokenFingerprint,
      pushToken: pushToken,
      alertToken: alertToken,
      relayGrant: grant
    )
  }

  /// This registration with whatever it lacks of the tokens and the grant that an earlier one
  /// gave, when both are for the same tokens.
  public func completed(by earlier: Self?) -> Self {
    guard let earlier, takesCalls, tokenFingerprint == earlier.tokenFingerprint else { return self }
    return .init(
      name: name,
      tokenFingerprint: tokenFingerprint,
      pushToken: pushToken ?? earlier.pushToken,
      alertToken: alertToken ?? earlier.alertToken,
      relayGrant: relayGrant ?? earlier.relayGrant
    )
  }
}

/// A message from the phone to the helper.
public enum PhoneMessage: Codable, Sendable, Equatable {
  case registered(PhoneRegistration)

  /// The person asked to call the agent from the app; `about` names the session when they asked
  /// from a notification about one.
  case callRequested(CallID, about: SessionKey? = nil)

  /// The phone's WebRTC offer for the call's audio.
  case offered(CallID, sdp: String)

  /// The handset has no WebRTC, and carries the call's audio over this link instead.
  case joined(CallID)

  /// What the handset's microphone heard next, in the packets ``CallAudioEncoder`` makes.
  case spoke(CallID, [Data])

  /// The person answered a ringing call.
  case answered(CallID)

  case ended(CallID, CallEnding)

  /// Whether the phone is unlocked.
  case unlocked(Bool)

  /// The person tapped Send for a draft the phone was showing.
  case sendTapped(CallID, draft: UUID, isAuthenticated: Bool)
}

/// Why a call has gone quiet while it is still under way.
public enum CallLull: String, Codable, Sendable {
  /// The voice is looking something up or checking with the Mac.
  case working

  /// Everything is dealt with, and the line stays open in case an agent comes straight back.
  case holding
}

/// A message from the helper to the phone.
public enum HelperMessage: Codable, Sendable, Equatable {
  /// The voice session's WebRTC answer to the phone's offer.
  case connected(CallID, sdp: String)

  /// The voice session is ready for a handset that ``PhoneMessage/joined(_:)`` the call, and its
  /// audio travels over this link.
  case carrying(CallID)

  /// What the voice said next, in the packets ``CallAudioEncoder`` makes.
  case voiced(CallID, [Data])

  /// The session the call is about now; sent as the call connects and each time it moves on to
  /// another session.
  case discussing(CallID, SessionKey)

  case cancelled(CallID, CallCancellation)

  case sessions([SessionSummary])

  /// The instruction awaiting the person's go-ahead, for the phone to show.
  case drafted(CallID, InstructionDraft)

  /// The drafted instruction went to the session; `draft` is absent from a helper that doesn't say
  /// which.
  case sent(CallID, draft: UUID? = nil)

  /// The person's tap, or their spoken yes, did not get the draft to the session; it is still
  /// theirs to send.
  case notSent(CallID, draft: UUID)

  /// The draft was dropped without being sent, so there is nothing left to send.
  case withdrawn(CallID, draft: UUID)

  /// Why the call has gone quiet, or `nil` once somebody speaks again.
  case lull(CallID, CallLull?)

  /// The relay the helper rings through, for the phone to ask for a grant; sent when the helper
  /// has none, or one that is due for renewal.
  case relay(URL)

  /// The helper rings with its own push key and lacks the phone's push tokens.
  case tokensNeeded

  /// How the phone reaches the helper from the next connection on; sent as the phone connects
  /// and whenever either way changes.
  ///
  /// `direct` is the helper's address without a relay, or `nil` when there is none. `relay` is
  /// the relay the helper waits at, or `nil` for the standard one.
  case reachable(direct: URL?, relay: URL?)
}

/// The JSON coding both ends of the phone link use.
public enum PhoneLinkCoding {
  /// Encodes a message as JSON text, with ISO 8601 dates.
  public static func encode(_ message: some Encodable) throws -> String {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let data = try encoder.encode(message)
    guard let text = String(bytes: data, encoding: .utf8) else {
      throw EncodingError.invalidValue(
        message,
        .init(codingPath: [], debugDescription: "The encoded message is not UTF-8.")
      )
    }
    return text
  }

  /// Decodes a message from JSON text, with ISO 8601 dates.
  public static func decode<Message: Decodable>(_: Message.Type, from text: String) throws
    -> Message
  {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(Message.self, from: Data(text.utf8))
  }
}
