public import Foundation
import HTTPTypes
public import Hummingbird
import PhoneIORelayProtocol

/// What the relay knows of a request: JSON with ISO 8601 dates, and small bodies only.
public struct RelayRequestContext: RequestContext {
  public var coreContext: CoreRequestContextStorage

  public var maxUploadSize: Int { 16 * 1024 }
  public var requestDecoder: JSONDecoder { RelayCoding.decoder }
  public var responseEncoder: JSONEncoder { RelayCoding.encoder }

  public init(source: Source) {
    coreContext = .init(source: source)
  }
}

/// Answers phones that ask for grants, and helpers that ask for rings and notifications.
public struct RelayServer: Sendable {
  private let sealer: GrantSealer
  private let apple: any ApplePushing
  let limits: RelayLimits
  let now: @Sendable () -> Date
  let links: LinkExchange

  /// - Parameters:
  ///   - sealer: Seals and opens the grants this relay hands out.
  ///   - apple: Where pushes go.
  ///   - limits: How often the relay may be asked for each thing.
  ///   - now: The relay's clock.
  public init(
    sealer: GrantSealer,
    apple: any ApplePushing,
    limits: RelayLimits = .standard,
    now: @escaping @Sendable () -> Date = { .now }
  ) {
    self.sealer = sealer
    self.apple = apple
    self.limits = limits
    self.now = now
    links = LinkExchange(linkLimit: limits.links.openLinks)
  }

  public func router() -> Router<RelayRequestContext> {
    let router = Router(context: RelayRequestContext.self)
    router.get("health") { _, _ in HTTPResponse.Status.ok }
    router.post(RouterPath(Relay.registrationsPath)) { request, context in
      let registration = try await request.decode(as: RelayRegistration.self, context: context)
      return try await grant(registration, to: request)
    }
    router.post(RouterPath(Relay.ringsPath)) { request, context in
      let ring = try await request.decode(as: RelayRing.self, context: context)
      return try await pass(on: ring, from: request)
    }
    router.post(RouterPath(Relay.noticesPath)) { request, context in
      let notice = try await request.decode(as: RelayNotice.self, context: context)
      return try await pass(on: notice, from: request)
    }
    return router
  }
}

// MARK: - Requests

extension RelayServer {
  private func grant(_ registration: RelayRegistration, to request: Request) async throws
    -> RelayGrant
  {
    guard registration.isWellFormed else { throw HTTPError(.badRequest) }
    try await admit(request.callerAddress, through: limits.registrations)
    return try sealer.seal(registration, at: now())
  }

  private func pass(on ring: RelayRing, from request: Request) async throws -> RelayReceipt {
    guard ring.isWellFormed else { throw HTTPError(.badRequest) }
    try await admit(request.callerAddress, through: limits.rings.perNetwork)
    let grant = try open(ring.grant)
    guard let token = grant.registration.pushToken else { throw HTTPError(.badRequest) }
    try await delivering(to: token, within: limits.rings.perToken) {
      () async throws(ApplePushError) in
      try await apple.ring(
        ring.announcement,
        token: token,
        environment: grant.registration.environment
      )
    }
    return try receipt(for: grant)
  }

  private func pass(on notice: RelayNotice, from request: Request) async throws -> RelayReceipt {
    guard notice.isWellFormed else { throw HTTPError(.badRequest) }
    try await admit(request.callerAddress, through: limits.notices.perNetwork)
    let grant = try open(notice.grant)
    guard let token = grant.registration.alertToken else { throw HTTPError(.badRequest) }
    try await delivering(to: token, within: limits.notices.perToken) {
      () async throws(ApplePushError) in
      try await apple.notify(notice, token: token, environment: grant.registration.environment)
    }
    return try receipt(for: grant)
  }

  private func open(_ sealed: String) throws -> OpenedGrant {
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

  private func receipt(for grant: OpenedGrant) throws -> RelayReceipt {
    RelayReceipt(renewedGrant: try sealer.renewal(of: grant, at: now()))
  }
}

extension RelayGrant: ResponseEncodable {}
extension RelayReceipt: ResponseEncodable {}

// MARK: - What the relay accepts

extension Request {
  /// The header in which Fly's proxy names the address a request came from.
  private static let clientAddressField = HTTPField.Name("Fly-Client-IP")

  /// The network the request came from; one shared name when no proxy says.
  var callerAddress: String {
    Self.clientAddressField.flatMap { headers[$0] }?.network ?? "unknown"
  }
}

extension String {
  private static let groupsInAddress = 8
  private static let groupsInNetwork = 4

  /// The first 64 bits of an IPv6 address, which one subscriber usually holds whole; any other
  /// address unchanged.
  fileprivate var network: String {
    guard contains(":"), !contains(".") else { return self }
    let halves = split(separator: "::", maxSplits: 1, omittingEmptySubsequences: false)
    let leading = halves[0].split(separator: ":")
    let trailing = halves.count > 1 ? halves[1].split(separator: ":") : []
    let elided = max(0, Self.groupsInAddress - leading.count - trailing.count)
    return (leading + Array(repeating: "0", count: elided) + trailing)
      .prefix(Self.groupsInNetwork)
      .map { String(UInt16($0, radix: 16) ?? 0, radix: 16) }
      .joined(separator: ":")
  }
}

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
