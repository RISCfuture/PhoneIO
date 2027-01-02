import Crypto
public import Foundation
public import PhoneIORelayProtocol

/// Why the relay turned a grant down.
public enum GrantError: Error, Equatable {
  /// The text is not a grant this relay sealed.
  case unreadable

  case expired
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
/// phones it serves. Nor can it take a grant back: one is good until it expires, or until Apple
/// stops serving the tokens inside it.
public struct GrantSealer: Sendable {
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
      expires: now.addingTimeInterval(RelayGrant.lifetime)
    )
    let box = try ChaChaPoly.seal(
      RelayCoding.encoder.encode(contents),
      using: key,
      authenticating: Self.purpose
    )
    return RelayGrant(sealed: box.combined.base64EncodedString(), expires: contents.expires)
  }

  /// The registration a grant was sealed for.
  public func open(_ sealed: String, at now: Date) throws(GrantError) -> RelayRegistration {
    guard let contents = contents(of: sealed) else { throw .unreadable }
    guard contents.expires > now else { throw .expired }
    return contents.registration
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
