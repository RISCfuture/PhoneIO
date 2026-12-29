import Crypto
public import Foundation
public import PhoneIORelayProtocol

/// Why the relay turned a grant down.
public enum GrantError: Error, Equatable {
  /// The text is not a grant this relay sealed.
  case unreadable

  case expired
}

/// A grant the relay has opened.
public struct OpenedGrant: Sendable, Equatable {
  public let registration: RelayRegistration
  public let expires: Date
}

extension String {
  /// Stands for a push token in the relay's counts, without being the token, and the same
  /// however the token's digits are cased.
  var tokenCountName: String {
    Data(SHA256.hash(data: Data(lowercased().utf8))).base64EncodedString()
  }
}

/// Seals phones' registrations into grants, and opens them again.
///
/// A grant holds everything the relay needs to reach a phone, so the relay keeps no record of the
/// phones it serves.
public struct GrantSealer: Sendable {
  /// How long a grant is honored.
  public static let lifetime: TimeInterval = 30 * 24 * 60 * 60

  /// The length of a sealing key.
  public static let keyByteCount = 32

  private static let purpose = Data("codes.tim.PhoneIO.relay-grant.v1".utf8)

  private let key: SymmetricKey
  private let retiredKeys: [SymmetricKey]

  /// - Parameters:
  ///   - key: The key new grants are sealed with.
  ///   - retiredKeys: Earlier keys, whose grants are still opened until they expire.
  public init(key: Data, retiredKeys: [Data] = []) {
    self.key = SymmetricKey(data: key)
    self.retiredKeys = retiredKeys.map { SymmetricKey(data: $0) }
  }

  public func seal(_ registration: RelayRegistration, at now: Date) throws -> RelayGrant {
    let contents = Contents(
      registration: registration,
      expires: now.addingTimeInterval(Self.lifetime)
    )
    let box = try ChaChaPoly.seal(
      RelayCoding.encoder.encode(contents),
      using: key,
      authenticating: Self.purpose
    )
    return RelayGrant(sealed: box.combined.base64EncodedString(), expires: contents.expires)
  }

  public func open(_ sealed: String, at now: Date) throws(GrantError) -> OpenedGrant {
    guard let contents = contents(of: sealed) else { throw .unreadable }
    guard contents.expires > now else { throw .expired }
    return OpenedGrant(registration: contents.registration, expires: contents.expires)
  }

  /// A fresh grant for a phone whose grant is past half its life, and `nil` for a younger one.
  public func renewal(of grant: OpenedGrant, at now: Date) throws -> RelayGrant? {
    guard grant.expires.timeIntervalSince(now) < Self.lifetime / 2 else { return nil }
    return try seal(grant.registration, at: now)
  }

  private func contents(of sealed: String) -> Contents? {
    guard let combined = Data(base64Encoded: sealed),
      let box = try? ChaChaPoly.SealedBox(combined: combined)
    else { return nil }
    return ([key] + retiredKeys).lazy
      .compactMap { try? ChaChaPoly.open(box, using: $0, authenticating: Self.purpose) }
      .compactMap { try? RelayCoding.decoder.decode(Contents.self, from: $0) }
      .first
  }

  private struct Contents: Codable {
    let registration: RelayRegistration
    let expires: Date
  }
}
