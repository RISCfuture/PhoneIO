public import Foundation
public import HTTPTypes
public import Hummingbird
public import NIOCore
import PhoneIORelayProtocol

/// What the relay knows of a request: JSON with ISO 8601 dates, and small bodies only.
public struct RelayRequestContext: RemoteAddressRequestContext {
  public var coreContext: CoreRequestContextStorage
  public let remoteAddress: SocketAddress?

  public var maxUploadSize: Int { 16 * 1024 }
  public var requestDecoder: JSONDecoder { RelayCoding.decoder }
  public var responseEncoder: JSONEncoder { RelayCoding.encoder }

  public init(source: Source) {
    coreContext = .init(source: source)
    remoteAddress = source.channel.remoteAddress
  }
}

/// Answers phones that ask for grants, and helpers that ask for rings and notifications.
public struct RelayServer: Sendable {
  private let sealer: GrantSealer
  private let apple: any ApplePushing
  private let callers: CallerNetworks
  let limits: RelayLimits
  let now: @Sendable () -> Date
  let links: LinkExchange

  /// - Parameters:
  ///   - sealer: Seals and opens the grants this relay hands out.
  ///   - apple: Where pushes go.
  ///   - clientAddressField: The header in which the proxy in front of the relay names a client's
  ///     address; `nil` when clients connect to the relay themselves.
  ///   - limits: How often the relay may be asked for each thing.
  ///   - now: The relay's clock.
  public init(
    sealer: GrantSealer,
    apple: any ApplePushing,
    clientAddressField: HTTPField.Name? = nil,
    limits: RelayLimits = .standard,
    now: @escaping @Sendable () -> Date = { .now }
  ) {
    self.sealer = sealer
    self.apple = apple
    callers = CallerNetworks(clientAddressField: clientAddressField)
    self.limits = limits
    self.now = now
    links = LinkExchange(limits: limits.links)
  }

  public func router() -> Router<RelayRequestContext> {
    let router = Router(context: RelayRequestContext.self)
    router.get("health") { _, _ in HTTPResponse.Status.ok }
    router.post(RouterPath(Relay.registrationsPath)) { request, context in
      let registration = try await request.decode(as: RelayRegistration.self, context: context)
      return try await grant(registration, to: network(of: request, in: context))
    }
    router.post(RouterPath(Relay.ringsPath)) { request, context in
      let ring = try await request.decode(as: RelayRing.self, context: context)
      return try await pass(on: ring, from: network(of: request, in: context))
    }
    router.post(RouterPath(Relay.noticesPath)) { request, context in
      let notice = try await request.decode(as: RelayNotice.self, context: context)
      return try await pass(on: notice, from: network(of: request, in: context))
    }
    return router
  }
}

// MARK: - Requests

extension RelayServer {
  /// The network a request came from, by which the relay limits how much it is asked.
  func network(of request: Request, in context: some RemoteAddressRequestContext) -> String {
    callers.network(of: request.headers, from: context.remoteAddress)
  }

  private func grant(_ registration: RelayRegistration, to network: String) async throws
    -> RelayGrant
  {
    guard registration.isWellFormed else { throw HTTPError(.badRequest) }
    try await admit(network, through: limits.registrations)
    return try sealer.seal(registration, at: now())
  }

  private func pass(on ring: RelayRing, from network: String) async throws
    -> HTTPResponse.Status
  {
    guard ring.isWellFormed else { throw HTTPError(.badRequest) }
    try await admit(network, through: limits.rings.perNetwork)
    let phone = try open(ring.grant)
    guard let token = phone.pushToken else { throw HTTPError(.badRequest) }
    try await delivering(to: token, within: limits.rings.perToken) {
      () async throws(ApplePushError) in
      try await apple.ring(
        ring.announcement,
        token: token,
        environment: phone.environment,
        device: phone.device
      )
    }
    return .ok
  }

  private func pass(on notice: RelayNotice, from network: String) async throws
    -> HTTPResponse.Status
  {
    guard notice.isWellFormed else { throw HTTPError(.badRequest) }
    try await admit(network, through: limits.notices.perNetwork)
    let phone = try open(notice.grant)
    guard let token = phone.alertToken else { throw HTTPError(.badRequest) }
    try await delivering(to: token, within: limits.notices.perToken) {
      () async throws(ApplePushError) in
      try await apple.notify(notice, token: token, environment: phone.environment)
    }
    return .ok
  }

  private func open(_ sealed: String) throws -> RelayRegistration {
    do {
      return try sealer.open(sealed, at: now())
    } catch {
      throw HTTPError(.unauthorized)
    }
  }

  private func admit(_ caller: String, through limiter: RateLimiter) async throws {
    guard await limiter.admits(caller, at: now()) else { throw HTTPError(.tooManyRequests) }
  }

  /// Sends a push that counts toward its token's share, unless Apple turns out not to serve
  /// the token.
  private func delivering(
    to token: String,
    within limiter: RateLimiter,
    _ deliver: () async throws(ApplePushError) -> Void
  ) async throws {
    let (phone, asked) = (token.tokenCountName, now())
    guard await limiter.admits(phone, at: asked) else { throw HTTPError(.tooManyRequests) }
    do {
      try await deliver()
    } catch .phoneGone {
      await limiter.uncount(phone, countedAt: asked)
      throw HTTPError(.gone)
    } catch .refused(let reason) {
      throw HTTPError(.badGateway, message: reason)
    }
  }
}

extension RelayGrant: ResponseEncodable {}

// MARK: - What the relay accepts

extension String {
  private static let longestToken = 200

  /// Whether the text could be a push token: hexadecimal digits, and not too many.
  fileprivate var isPushToken: Bool {
    !isEmpty && utf8.count <= Self.longestToken && utf8.allSatisfy(\.isHexDigit)
  }

  fileprivate func isNoLonger(than limit: Int) -> Bool { !isEmpty && utf8.count <= limit }
}

extension UInt8 {
  fileprivate var isHexDigit: Bool {
    switch self {
      case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "a")...UInt8(ascii: "f"),
        UInt8(ascii: "A")...UInt8(ascii: "F"):
        true
      default: false
    }
  }
}

extension RelayRegistration {
  fileprivate var isWellFormed: Bool {
    let tokens = [pushToken, alertToken].compactMap(\.self)
    return !tokens.isEmpty && tokens.allSatisfy(\.isPushToken)
  }
}

extension RelayRing {
  private static let longestCaller = 64

  fileprivate var isWellFormed: Bool { announcement.caller.isNoLonger(than: Self.longestCaller) }
}

extension RelayNotice {
  private static let longestTitle = 200
  private static let longestBody = 1_000

  /// As long as Apple lets a notification's collapse identifier be.
  private static let longestSession = 64

  fileprivate var isWellFormed: Bool {
    title.isNoLonger(than: Self.longestTitle) && body.isNoLonger(than: Self.longestBody)
      && session.isNoLonger(than: Self.longestSession)
  }
}
