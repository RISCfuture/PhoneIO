import CryptoKit
public import Foundation

/// What a phone and a helper share from pairing, as a link through a relay uses it.
public struct LinkSecret: Sendable {
  private static let keyByteCount = 32
  private static let channelPurpose = Data("PhoneIO link channel".utf8)
  private static let handshakePurpose = Data("PhoneIO link handshake".utf8)

  private let token: SymmetricKey
  private let handset: Handset

  /// Names the pair to a relay, which can work out nothing of the secret from it.
  public var channel: RelayLinkChannel {
    let name = derived(for: Self.channelPurpose)
      .map { ($0 < 0x10 ? "0" : "") + String($0, radix: 16) }
      .joined()
    guard let channel = RelayLinkChannel(name: name) else {
      preconditionFailure("A derived key is always thirty-two bytes")
    }
    return channel
  }

  /// What only the two ends can mix into the keys of a conversation.
  fileprivate var handshakeSalt: Data { derived(for: Self.handshakePurpose) }

  /// - Parameters:
  ///   - token: The pairing token, which the phone read from the Mac's screen.
  ///   - handset: The device that meets the helper. Each has a channel and keys of its own, so
  ///     one never takes another's place at a relay.
  public init(token: String, handset: Handset = .phone) {
    self.token = SymmetricKey(data: Data(token.utf8))
    self.handset = handset
  }

  private func derived(for purpose: Data) -> Data {
    HKDF<SHA256>.deriveKey(
      inputKeyMaterial: token,
      info: handset == .phone ? purpose : purpose + Data(" for a \(handset.rawValue)".utf8),
      outputByteCount: Self.keyByteCount
    ).bytes
  }
}

/// One end's part in agreeing the keys of a conversation.
///
/// Each end sends the other its ``hello`` and answers the one it receives. The keys come from a
/// fresh key agreement mixed with the pairing secret, so a relay that carries both hellos can
/// neither read the conversation nor take part in it, and a secret that leaks later opens none
/// of the conversations held before.
public struct LinkHandshake: Sendable {
  private static let version: UInt8 = 1
  private static let keyByteCount = 32
  private static let purpose = Data("PhoneIO link v1".utf8)

  private let secret: LinkSecret
  private let role: RelayLinkRole
  private let key = Curve25519.KeyAgreement.PrivateKey()

  /// What to send the other end.
  public var hello: Data { Data([Self.version]) + key.publicKey.rawRepresentation }

  public init(secret: LinkSecret, role: RelayLinkRole) {
    self.secret = secret
    self.role = role
  }

  /// Works out the conversation's keys from the other end's hello.
  ///
  /// - Throws: ``LinkSecurityError/unreadableHello`` when the hello is not one this version
  ///   answers.
  public func channel(answering peerHello: Data) throws(LinkSecurityError) -> SecureLinkChannel {
    guard peerHello.first == Self.version,
      let peer = try? Curve25519.KeyAgreement.PublicKey(
        rawRepresentation: peerHello.dropFirst()
      ),
      let agreed = try? key.sharedSecretFromKeyAgreement(with: peer)
    else { throw .unreadableHello }
    let hellos = role == .phone ? hello + peerHello : peerHello + hello
    func conversationKey(from sender: RelayLinkRole) -> SymmetricKey {
      agreed.hkdfDerivedSymmetricKey(
        using: SHA256.self,
        salt: secret.handshakeSalt,
        sharedInfo: Self.purpose + hellos + Data(sender.rawValue.utf8),
        outputByteCount: Self.keyByteCount
      )
    }
    return SecureLinkChannel(
      sealing: conversationKey(from: role),
      opening: conversationKey(from: role == .phone ? .helper : .phone)
    )
  }
}

/// One thing an end of a link says to the other.
public enum LinkFrame: Sendable, Equatable {
  /// A message of the phone link, as JSON text.
  case message(String)

  /// Asks the other end for a sign of life.
  case ping

  /// Answers a ``ping``.
  case pong
}

/// One end's keys for a conversation, and its place in it.
///
/// Frames are numbered in the order they are sealed, and a frame opens only in that order, so one
/// that is dropped, repeated or reordered on the way ends the conversation.
public struct SecureLinkChannel: Sendable {
  private let sealingKey: SymmetricKey
  private let openingKey: SymmetricKey
  private var sealed: UInt64 = 0
  private var opened: UInt64 = 0

  fileprivate init(sealing: SymmetricKey, opening: SymmetricKey) {
    sealingKey = sealing
    openingKey = opening
  }

  /// Encrypts a frame for the other end.
  public mutating func seal(_ frame: LinkFrame) throws(LinkSecurityError) -> Data {
    defer { sealed += 1 }
    do {
      let box = try ChaChaPoly.seal(frame.plaintext, using: sealingKey, nonce: .numbered(sealed))
      return box.ciphertext + box.tag
    } catch {
      throw .unreadableFrame
    }
  }

  /// Decrypts the next frame from the other end.
  ///
  /// - Throws: ``LinkSecurityError/unreadableFrame`` when the frame is not the other end's next.
  public mutating func open(_ sealedFrame: Data) throws(LinkSecurityError) -> LinkFrame {
    let tagStart = sealedFrame.endIndex - ChaChaPoly.tagByteCount
    guard tagStart >= sealedFrame.startIndex,
      let box = try? ChaChaPoly.SealedBox(
        nonce: .numbered(opened),
        ciphertext: sealedFrame[..<tagStart],
        tag: sealedFrame[tagStart...]
      ),
      let plaintext = try? ChaChaPoly.open(box, using: openingKey),
      let frame = LinkFrame(plaintext: plaintext)
    else { throw .unreadableFrame }
    opened += 1
    return frame
  }
}

/// Why a link through a relay could not be trusted.
public enum LinkSecurityError: Error, Equatable {
  /// The other end's hello is not one this version answers.
  case unreadableHello

  /// A frame did not come from the other end of this conversation, or came out of turn.
  case unreadableFrame
}

extension LinkFrame {
  fileprivate var plaintext: Data {
    switch self {
      case .message(let text): Data([Kind.message.rawValue]) + Data(text.utf8)
      case .ping: Data([Kind.ping.rawValue])
      case .pong: Data([Kind.pong.rawValue])
    }
  }

  fileprivate init?(plaintext: Data) {
    switch plaintext.first.flatMap(Kind.init(rawValue:)) {
      case .message:
        guard let text = String(bytes: plaintext.dropFirst(), encoding: .utf8) else { return nil }
        self = .message(text)
      case .ping: self = .ping
      case .pong: self = .pong
      case nil: return nil
    }
  }

  private enum Kind: UInt8 {
    case message
    case ping
    case pong
  }
}

extension ChaChaPoly {
  fileprivate static let tagByteCount = 16
}

extension ChaChaPoly.Nonce {
  private static let byteCount = 12

  /// The nonce of a key's `count`th frame.
  fileprivate static func numbered(_ count: UInt64) -> Self {
    let number = Data(
      (0..<UInt64.bitWidth / 8).reversed().map { UInt8(truncatingIfNeeded: count >> ($0 * 8)) }
    )
    let padding = Data(count: byteCount - number.count)
    guard let nonce = try? Self(data: padding + number) else {
      preconditionFailure("Twelve bytes always make a nonce")
    }
    return nonce
  }
}

extension SymmetricKey {
  fileprivate var bytes: Data { unsafe withUnsafeBytes { unsafe Data($0) } }
}
