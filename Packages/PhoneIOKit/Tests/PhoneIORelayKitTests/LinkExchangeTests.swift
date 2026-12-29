import NIOCore
import PhoneIORelayProtocol
import Testing

@testable import PhoneIORelayKit

struct `Bringing a helper and its phone together` {
  private static let channel = RelayLinkChannel(name: String(repeating: "ab", count: 32))!

  private let exchange = LinkExchange(linkLimit: 1)

  @Test
  func `tells both ends once the second arrives, and passes on what each says`() async throws {
    let helper = try #require(await exchange.join(Self.channel, as: .helper))
    let phone = try #require(await exchange.join(Self.channel, as: .phone))
    var toHelper = helper.deliveries.makeAsyncIterator()
    var toPhone = phone.deliveries.makeAsyncIterator()

    #expect(await toHelper.next() == .signal(.joined))
    #expect(await toPhone.next() == .signal(.joined))

    await exchange.pass(ByteBuffer(string: "sealed"), from: phone)
    #expect(await toHelper.next() == .message(ByteBuffer(string: "sealed")))
  }

  @Test
  func `lets a phone that arrives first wait for its helper`() async throws {
    let phone = try #require(await exchange.join(Self.channel, as: .phone))
    _ = try #require(await exchange.join(Self.channel, as: .helper))
    var toPhone = phone.deliveries.makeAsyncIterator()

    #expect(await toPhone.next() == .signal(.joined))
  }

  @Test
  func `keeps a helper waiting when its phone leaves`() async throws {
    let helper = try #require(await exchange.join(Self.channel, as: .helper))
    let phone = try #require(await exchange.join(Self.channel, as: .phone))
    var toHelper = helper.deliveries.makeAsyncIterator()

    await exchange.leave(phone)

    #expect(await toHelper.next() == .signal(.joined))
    #expect(await toHelper.next() == .signal(.left))
    _ = try #require(await exchange.join(Self.channel, as: .phone))
    #expect(await toHelper.next() == .signal(.joined))
  }

  @Test
  func `disconnects a phone whose helper leaves`() async throws {
    let helper = try #require(await exchange.join(Self.channel, as: .helper))
    let phone = try #require(await exchange.join(Self.channel, as: .phone))
    var toPhone = phone.deliveries.makeAsyncIterator()

    await exchange.leave(helper)

    #expect(await toPhone.next() == .signal(.joined))
    #expect(await toPhone.next() == nil)
  }

  @Test
  func `has no room for more links than its limit`() async throws {
    _ = try #require(await exchange.join(Self.channel, as: .helper))
    let another = RelayLinkChannel(name: String(repeating: "cd", count: 32))!

    #expect(await exchange.join(another, as: .helper) == nil)
  }
}
