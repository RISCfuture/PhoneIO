import Foundation
public import Hummingbird
import HummingbirdWebSocket
public import NIOCore
import PhoneIORelayProtocol

/// What the relay knows of a request to join a link.
private struct RelayLinkContext: RemoteAddressRequestContext, WebSocketRequestContext {
  var coreContext: CoreRequestContextStorage
  let remoteAddress: SocketAddress?
  let webSocket = WebSocketHandlerReference<Self>()
  private let connection: any Channel

  init(source: Source) {
    coreContext = .init(source: source)
    connection = source.channel
    remoteAddress = connection.remoteAddress
  }

  /// Closes the connection after `delay`, without waiting for what is still being written to it.
  func close(after delay: TimeAmount) {
    connection.eventLoop.scheduleTask(in: delay) { connection.close(promise: nil) }
  }
}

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

  /// The relay as an application that answers requests and carries links.
  ///
  /// - Parameters:
  ///   - address: Where to listen.
  ///   - onServerRunning: Told of the listening channel once connections can be made to it.
  public func application(
    listeningAt address: BindAddress,
    onServerRunning: @escaping @Sendable (any Channel) async -> Void = { _ in }
  ) -> some ApplicationProtocol {
    Application(
      router: router(),
      server: .http1WebSocketUpgrade(
        webSocketRouter: linkRouter(),
        configuration: .init(ws: .init(maxFrameSize: limits.links.messageBytes))
      ),
      configuration: .init(address: address),
      onServerRunning: onServerRunning
    )
  }

  /// The routes on which helpers and phones meet to pass each other messages.
  private func linkRouter() -> Router<RelayLinkContext> {
    let router = Router(context: RelayLinkContext.self)
    let path = "\(Relay.linksPath)/:\(Self.channelParameter)/:\(Self.roleParameter)"
    router.ws(RouterPath(path)) { request, context in
      guard Self.end(named: context.parameters) != nil,
        await limits.links.joins.admits(network(of: request, in: context), at: now())
      else { return .dontUpgrade }
      return .upgrade([:])
    } onUpgrade: { inbound, outbound, context in
      guard let (channel, role) = Self.end(named: context.requestContext.parameters),
        let seat = await links.join(
          channel,
          as: role,
          from: network(of: context.request, in: context.requestContext),
          closingWith: context.requestContext.close(after:)
        )
      else { return }
      defer { Task { await links.leave(seat) } }
      try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask { try await deliver(to: seat, over: outbound) }
        group.addTask { try await pass(on: inbound, from: seat) }
        try await group.next()
        group.cancelAll()
      }
    }
    return router
  }

  /// Writes what the exchange has for one end until the exchange disconnects it.
  private func deliver(to seat: LinkExchange.Seat, over outbound: WebSocketOutboundWriter)
    async throws
  {
    for await delivery in seat.deliveries {
      switch delivery {
        case .signal(let signal): try await outbound.write(.text(signal.rawValue))
        case .message(let message): try await outbound.write(.binary(message))
      }
      await links.delivered(delivery, to: seat)
    }
  }

  /// Hands on what one end says until it stops, or says more than its share.
  ///
  /// Helpers and phones send each message as one frame. An end that splits one up is turned away,
  /// since pieces that never add up to a message would be held for as long as it kept sending them.
  private func pass(on inbound: WebSocketInboundStream, from seat: LinkExchange.Seat)
    async throws
  {
    var share = LinkShare(limit: limits.links.bytesPerMinute)
    for try await frame in inbound {
      guard frame.fin, frame.opcode != .continuation else { return }
      guard share.covers(frame.data.readableBytes, at: now()) else { return }
      guard frame.opcode == .binary else { continue }
      await links.pass(frame.data.compacted, from: seat)
    }
  }
}

extension ByteBuffer {
  /// A copy that holds nothing but the readable bytes. A buffer read from a connection may be a
  /// slice that keeps everything it was read with in memory.
  fileprivate var compacted: ByteBuffer { ByteBuffer(bytes: readableBytesView) }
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
