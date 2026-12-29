import Foundation
public import Hummingbird
public import HummingbirdWebSocket
import NIOCore
import PhoneIORelayProtocol

// MARK: - Links

extension RelayServer {
  private static let channelParameter = "channel"
  private static let roleParameter = "role"

  private static func end(named parameters: Parameters) -> (RelayLinkChannel, RelayLinkRole)? {
    guard let channel = parameters.get(channelParameter).flatMap(RelayLinkChannel.init(name:)),
      let role = parameters.get(roleParameter).flatMap(RelayLinkRole.init(rawValue:))
    else { return nil }
    return (channel, role)
  }

  /// Writes what the exchange has for one end until the exchange disconnects it.
  private static func deliver(
    _ deliveries: AsyncStream<LinkExchange.Delivery>,
    to outbound: WebSocketOutboundWriter
  ) async throws {
    for await delivery in deliveries {
      switch delivery {
        case .signal(let signal): try await outbound.write(.text(signal.rawValue))
        case .message(let message): try await outbound.write(.binary(message))
      }
    }
  }

  /// The routes on which helpers and phones meet to pass each other messages.
  public func linkRouter() -> Router<BasicWebSocketRequestContext> {
    let router = Router(context: BasicWebSocketRequestContext.self)
    let path = "\(Relay.linksPath)/:\(Self.channelParameter)/:\(Self.roleParameter)"
    router.ws(RouterPath(path)) { request, context in
      guard Self.end(named: context.parameters) != nil,
        await limits.links.joins.admits(request.callerAddress, at: now())
      else { return .dontUpgrade }
      return .upgrade([:])
    } onUpgrade: { inbound, outbound, context in
      guard let (channel, role) = Self.end(named: context.requestContext.parameters),
        let seat = await links.join(channel, as: role)
      else { return }
      defer { Task { await links.leave(seat) } }
      try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask { try await Self.deliver(seat.deliveries, to: outbound) }
        group.addTask { try await pass(on: inbound, from: seat) }
        try await group.next()
        group.cancelAll()
      }
    }
    return router
  }

  /// Hands on what one end says until it stops, or says more than its share.
  private func pass(on inbound: WebSocketInboundStream, from seat: LinkExchange.Seat)
    async throws
  {
    var share = LinkShare(limit: limits.links.bytesPerMinute)
    for try await frame in inbound.messages(maxSize: limits.links.messageBytes) {
      guard case .binary(let message) = frame else { continue }
      guard share.covers(message.readableBytes, at: now()) else { return }
      await links.pass(message, from: seat)
    }
  }
}

/// How much one end of a link has said in the current minute.
private struct LinkShare {
  private static let window: TimeInterval = 60

  let limit: Int
  private var windowStart = Date.distantPast
  private var spent = 0

  init(limit: Int) {
    self.limit = limit
  }

  /// Counts `bytes`, unless they would take the end past its share.
  mutating func covers(_ bytes: Int, at now: Date) -> Bool {
    if now.timeIntervalSince(windowStart) >= Self.window { (windowStart, spent) = (now, 0) }
    spent += bytes
    return spent <= limit
  }
}
