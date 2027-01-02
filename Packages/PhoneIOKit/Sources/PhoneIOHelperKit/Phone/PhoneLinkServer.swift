import HTTPTypes
import Hummingbird
import HummingbirdWebSocket
import NIOCore
import PhoneIOCore

/// Serves the phone link on a loopback port; Tailscale carries it to the phone.
struct PhoneLinkServer: Sendable {
  private static let messageLimit = 1 << 20
  private static let bearerPrefix = "Bearer "

  private let link: PhoneLink
  private let secrets: any SecretStore
  private let port: Int

  init(link: PhoneLink, secrets: any SecretStore, port: Int) {
    self.link = link
    self.secrets = secrets
    self.port = port
  }

  /// Runs until the task is cancelled.
  ///
  /// - Parameter onServerRunning: Told of the listening channel once a phone can connect to it.
  func run(
    onServerRunning: @escaping @Sendable (any Channel) async -> Void = { _ in }
  ) async throws {
    let router = Router(context: BasicWebSocketRequestContext.self)
    router.ws("link") { request, _ in
      isAuthorized(request) ? .upgrade([:]) : .dontUpgrade
    } onUpgrade: { inbound, outbound, _ in
      try await serve(inbound: inbound, outbound: outbound)
    }
    let application = Application(
      router: Router(),
      server: .http1WebSocketUpgrade(
        webSocketRouter: router,
        configuration: .init(ws: .init(maxFrameSize: Self.messageLimit))
      ),
      configuration: .init(address: .hostname("127.0.0.1", port: port)),
      onServerRunning: onServerRunning
    )
    try await application.run()
  }

  private func isAuthorized(_ request: Request) -> Bool {
    guard
      let header = request.headers[.authorization], header.hasPrefix(Self.bearerPrefix),
      let token = try? secrets.read(.pairingToken)
    else { return false }
    return header.dropFirst(Self.bearerPrefix.count).utf8.elementsEqualInConstantTime(token.utf8)
  }

  private func serve(inbound: WebSocketInboundStream, outbound: WebSocketOutboundWriter)
    async throws
  {
    let (id, outgoing) = await link.connect()
    defer { Task { await link.disconnect(id) } }
    try await withThrowingTaskGroup(of: Void.self) { group in
      group.addTask {
        for await message in outgoing {
          try await outbound.write(.text(PhoneLinkCoding.encode(message)))
        }
      }
      group.addTask {
        for try await frame in inbound.messages(maxSize: Self.messageLimit) {
          guard case .text(let text) = frame else { continue }
          await link.receive(text)
        }
      }
      try await group.next()
      group.cancelAll()
    }
  }
}

extension Sequence<UInt8> {
  /// Compares without stopping at the first difference, so timing reveals nothing about a secret.
  fileprivate func elementsEqualInConstantTime(_ other: some Sequence<UInt8>) -> Bool {
    let mine = Array(self), theirs = Array(other)
    guard mine.count == theirs.count else { return false }
    return zip(mine, theirs).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
  }
}
