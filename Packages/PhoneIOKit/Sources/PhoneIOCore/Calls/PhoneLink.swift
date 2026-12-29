public import Foundation
@_exported public import PhoneIORelayProtocol

/// Identifies one call, from the push that announces it to its end.
public typealias CallID = UUID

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
}

extension CallCancellation: Codable {}

/// What identifies a phone to the helper and lets the helper ring it.
public struct PhoneRegistration: Codable, Sendable, Equatable {
  /// What the helper's notifications and the phone app agree on.
  public typealias Alert = PhoneAlert

  /// The phone's name, for display.
  public let name: String

  /// The PushKit token, hex-encoded; absent until the system issues one.
  public let pushToken: String?

  /// The token for notifications, hex-encoded; absent until the system issues one.
  public let alertToken: String?

  /// A relay's leave to ring this phone; absent when the phone has not asked a relay for one.
  public let relayGrant: RelayGrant?

  public init(
    name: String,
    pushToken: String?,
    alertToken: String? = nil,
    relayGrant: RelayGrant? = nil
  ) {
    self.name = name
    self.pushToken = pushToken
    self.alertToken = alertToken
    self.relayGrant = relayGrant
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

  /// The relay the helper rings through, for the phone to ask for a grant; sent as the phone
  /// connects.
  case relay(URL)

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
