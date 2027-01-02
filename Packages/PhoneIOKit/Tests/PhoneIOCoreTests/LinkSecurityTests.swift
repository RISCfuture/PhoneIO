import Foundation
import Testing

@testable import PhoneIOCore

struct `Securing the link through a relay` {
  private static let secret = LinkSecret(token: "the-pairing-token")

  /// The channels of a phone and a helper that have answered each other's hellos.
  private static func conversation(
    helperHolding helperSecret: LinkSecret = secret
  ) throws -> (phone: SecureLinkChannel, helper: SecureLinkChannel) {
    let phone = LinkHandshake(secret: secret, role: .phone)
    let helper = LinkHandshake(secret: helperSecret, role: .helper)
    return (
      try phone.channel(answering: helper.hello), try helper.channel(answering: phone.hello)
    )
  }

  @Test
  func `lets the two ends that share a pairing token read each other`() throws {
    var (phone, helper) = try Self.conversation()

    #expect(
      try helper.open(try phone.seal(.message("from the phone"))) == .message("from the phone")
    )
    #expect(try phone.open(try helper.seal(.ping)) == .ping)
  }

  @Test
  func `keeps out an end that holds another token`() throws {
    var (phone, stranger) = try Self.conversation(helperHolding: LinkSecret(token: "a-guess"))
    let sealed = try stranger.seal(.message("from a stranger"))

    #expect(throws: LinkSecurityError.unreadableFrame) { try phone.open(sealed) }
  }

  @Test
  func `refuses a frame that arrives again or out of turn`() throws {
    var (phone, helper) = try Self.conversation()
    let first = try phone.seal(.message("first"))
    let second = try phone.seal(.message("second"))

    #expect(throws: LinkSecurityError.unreadableFrame) { try helper.open(second) }
    #expect(try helper.open(first) == .message("first"))
    #expect(throws: LinkSecurityError.unreadableFrame) { try helper.open(first) }
  }

  @Test
  func `names a pair to the relay without giving the token away`() {
    let channel = Self.secret.channel

    #expect(channel == LinkSecret(token: "the-pairing-token").channel)
    #expect(channel != LinkSecret(token: "another-token").channel)
    #expect(channel != LinkSecret(token: "the-pairing-token", handset: .watch).channel)
    #expect(!channel.name.contains("the-pairing-token"))
  }

  @Test
  func `pairs a phone with a Mac that has no direct address`() throws {
    let invitation = PairingInvitation(endpoint: nil, token: "token", macName: "Studio")

    #expect(try PairingInvitation(url: invitation.url) == invitation)
    #expect(invitation.linkRelay == Relay.standard)
  }
}
