public import Foundation

/// The service that passes rings and notifications on to Apple for people without a push key.
public enum Relay {
  /// The relay PhoneIO uses unless told of another.
  public static let standard = URL(string: "https://phoneio-relay.fly.dev")!

  /// Where a phone exchanges its push tokens for a grant.
  public static let registrationsPath = "v1/registrations"

  /// Where a helper asks for a phone to be rung.
  public static let ringsPath = "v1/rings"

  /// Where a helper asks for a notification to be put on a phone.
  public static let noticesPath = "v1/notices"

  /// Where a helper and its phone meet, each at `<path>/<channel>/<role>`, to pass each other
  /// messages the relay cannot read.
  public static let linksPath = "v1/links"

  /// Where one end of a link meets the other at `relay`.
  public static func linkAddress(
    at relay: URL,
    channel: RelayLinkChannel,
    role: RelayLinkRole
  ) -> URL {
    var components = URLComponents(url: relay, resolvingAgainstBaseURL: false) ?? URLComponents()
    components.scheme = components.scheme == "http" ? "ws" : "wss"
    let path = components.path.hasSuffix("/") ? components.path : components.path + "/"
    components.path = path + "\(linksPath)/\(channel.name)/\(role.rawValue)"
    return components.url ?? relay
  }
}

/// Which end of a link a caller is.
public enum RelayLinkRole: String, Sendable {
  case helper
  case phone
}

/// What a relay tells one end of a link about the other, as a text message. Everything the ends
/// say to each other is binary.
public enum RelayLinkSignal: String, Sendable {
  /// The other end is there to be talked to.
  case joined

  /// The phone went away. Only a helper is told, and it stays to wait for the next.
  case left
}

/// Names the link of one paired helper and phone to a relay, which learns nothing else from it.
public struct RelayLinkChannel: Sendable, Hashable {
  private static let nameLength = 64

  /// Sixty-four lowercase hexadecimal digits.
  public let name: String

  /// - Returns: `nil` unless `name` is sixty-four lowercase hexadecimal digits.
  public init?(name: String) {
    let digits = name.utf8
    guard
      digits.count == Self.nameLength,
      digits.allSatisfy({
        (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0)
          || (UInt8(ascii: "a")...UInt8(ascii: "f")).contains($0)
      })
    else { return nil }
    self.name = name
  }
}

/// A phone's push tokens, as it hands them to a relay.
public struct RelayRegistration: Codable, Sendable, Equatable {
  /// The PushKit token, hex-encoded; absent until the system issues one.
  public let pushToken: String?

  /// The token for notifications, hex-encoded; absent until the system issues one.
  public let alertToken: String?

  public let environment: PushEnvironment

  /// The device the tokens belong to.
  public let device: PushDevice

  public init(
    pushToken: String?,
    alertToken: String?,
    environment: PushEnvironment,
    device: PushDevice = .phone
  ) {
    self.pushToken = pushToken
    self.alertToken = alertToken
    self.environment = environment
    self.device = device
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    pushToken = try container.decodeIfPresent(String.self, forKey: .pushToken)
    alertToken = try container.decodeIfPresent(String.self, forKey: .alertToken)
    environment = try container.decode(PushEnvironment.self, forKey: .environment)
    device = try container.decodeIfPresent(PushDevice.self, forKey: .device) ?? .phone
  }
}

/// A relay's leave to ring and notify one phone, in a form only that relay can read.
///
/// A relay seals a grant for whoever names the phone's push tokens, and for nobody else. The phone
/// keeps its tokens from a helper that rings through a relay, so a helper can use the grant it was
/// given and cannot make it last longer.
public struct RelayGrant: Codable, Sendable, Equatable {
  /// How long a relay honors a grant.
  public static let lifetime: TimeInterval = 30 * 24 * 60 * 60

  /// How old a grant gets before its phone replaces it, which only happens while the phone and its
  /// helper are in touch.
  private static let renewalAge: TimeInterval = 24 * 60 * 60

  /// The phone's registration, encrypted by the relay.
  public let sealed: String

  /// When the relay stops honoring the grant.
  public let expires: Date

  public init(sealed: String, expires: Date) {
    self.sealed = sealed
    self.expires = expires
  }

  /// Whether the phone should ask for a fresh grant in place of this one.
  public func isDueForRenewal(at now: Date) -> Bool {
    expires.timeIntervalSince(now) < Self.lifetime - Self.renewalAge
  }
}

/// Asks a relay to make a phone ring.
public struct RelayRing: Codable, Sendable, Equatable {
  /// The ``RelayGrant/sealed`` text of the phone's grant.
  public let grant: String

  public let announcement: CallAnnouncement

  public init(grant: String, announcement: CallAnnouncement) {
    self.grant = grant
    self.announcement = announcement
  }
}

/// Asks a relay to put a notification about one session on a phone.
public struct RelayNotice: Codable, Sendable, Equatable {
  /// The ``RelayGrant/sealed`` text of the phone's grant.
  public let grant: String

  public let title: String
  public let body: String

  /// The session the notification is about, as the phone app reads it back.
  public let session: String

  /// Whether the notification offers to call about the session.
  public let offersCallBack: Bool

  public init(grant: String, title: String, body: String, session: String, offersCallBack: Bool) {
    self.grant = grant
    self.title = title
    self.body = body
    self.session = session
    self.offersCallBack = offersCallBack
  }
}

/// The JSON coding a relay and its callers use, with ISO 8601 dates.
public enum RelayCoding {
  /// An encoder for what is sent to a relay, and for what it answers.
  public static var encoder: JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    return encoder
  }

  /// A decoder for what a relay is sent, and for what it answers.
  public static var decoder: JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return decoder
  }
}
