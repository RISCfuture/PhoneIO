import NIOCore
import PhoneIORelayProtocol
import Testing

@testable import PhoneIORelayKit

struct `Bringing a helper and its phone together` {
  private static let channel = RelayLinkChannel(name: String(repeating: "ab", count: 32))!
  private static let anotherChannel = RelayLinkChannel(name: String(repeating: "cd", count: 32))!

  private let exchange = LinkExchange(limits: .roomy(openLinks: 1))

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

    #expect(await exchange.join(Self.anotherChannel, as: .helper) == nil)
  }

  @Test
  func `has no room for a network's connections past its share until one of them closes`()
    async throws
  {
    let exchange = LinkExchange(limits: .roomy(connectionsPerNetwork: 1))
    let helper = try #require(await exchange.join(Self.channel, as: .helper, from: "a"))

    #expect(await exchange.join(Self.channel, as: .phone, from: "a") == nil)
    #expect(await exchange.join(Self.channel, as: .phone, from: "b") != nil)
    await exchange.leave(helper)
    #expect(await exchange.join(Self.channel, as: .helper, from: "a") != nil)
  }

  @Test
  func `cuts off an end that lets too much wait, and keeps one that catches up`() async throws {
    let exchange = LinkExchange(limits: .roomy(backlogBytes: 100))
    let (closings, closing) = AsyncStream.makeStream(of: TimeAmount.self)
    let helper = try #require(await exchange.join(Self.channel, as: .helper))
    let phone = try #require(
      await exchange.join(Self.channel, as: .phone) { closing.yield($0) }
    )
    let message = ByteBuffer(repeating: 0, count: 60)
    var toHelper = helper.deliveries.makeAsyncIterator()
    #expect(await toHelper.next() == .signal(.joined))

    await exchange.pass(message, from: helper)
    await exchange.delivered(.message(message), to: phone)
    await exchange.pass(message, from: helper)
    await exchange.pass(message, from: helper)

    #expect(await closings.first { _ in true } == .zero)
    #expect(await toHelper.next() == .signal(.left))
  }

  @Test
  func `cuts off the end furthest behind when too much waits for all of them together`()
    async throws
  {
    let exchange = LinkExchange(limits: .roomy(totalBacklogBytes: 100))
    let (closings, closing) = AsyncStream.makeStream(of: RelayLinkChannel.self)
    for (channel, bytes) in [(Self.channel, 60), (Self.anotherChannel, 30)] {
      let helper = try #require(await exchange.join(channel, as: .helper))
      _ = try #require(await exchange.join(channel, as: .phone) { _ in closing.yield(channel) })
      await exchange.pass(ByteBuffer(repeating: 0, count: bytes), from: helper)
    }

    #expect(await closings.first { _ in true } == Self.channel)
  }
}

extension LinkExchange {
  /// Joins from a network of no account, unless the test is about where connections come from or
  /// how they are closed.
  fileprivate func join(
    _ channel: RelayLinkChannel,
    as role: RelayLinkRole,
    from network: String = "anywhere",
    close: @escaping @Sendable (TimeAmount) -> Void = { _ in }
  ) -> Seat? {
    join(channel, as: role, from: network, closingWith: close)
  }
}

extension LinkLimits {
  /// Limits with room to spare for everything but what a test is about.
  fileprivate static func roomy(
    openLinks: Int = 10,
    connectionsPerNetwork: Int = 10,
    backlogBytes: Int = 1_000,
    totalBacklogBytes: Int = 10_000
  ) -> Self {
    .init(
      joins: RateLimiter(limit: 10, window: 60),
      openLinks: openLinks,
      connectionsPerNetwork: connectionsPerNetwork,
      messageBytes: 1_000,
      bytesPerMinute: 10_000,
      backlogBytes: backlogBytes,
      totalBacklogBytes: totalBacklogBytes
    )
  }
}
