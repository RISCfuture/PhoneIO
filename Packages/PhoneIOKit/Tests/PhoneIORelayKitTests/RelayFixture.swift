import Foundation
import HTTPTypes
import Hummingbird
import HummingbirdTesting
import NIOCore
import PhoneIORelayKit
import PhoneIORelayProtocol

/// Stands in for Apple: records what it was asked to send, or refuses it.
actor FakeApple: ApplePushing {
  private(set) var rings: [Push] = []
  private(set) var notices: [Push] = []
  private var refusal: ApplePushError?

  func refuse(with refusal: ApplePushError) {
    self.refusal = refusal
  }

  func ring(
    _: CallAnnouncement,
    token: String,
    environment: PushEnvironment,
    device: PushDevice
  ) throws(ApplePushError) {
    if let refusal { throw refusal }
    rings.append(Push(token: token, environment: environment, device: device))
  }

  func notify(
    _: RelayNotice,
    token: String,
    environment: PushEnvironment
  ) throws(ApplePushError) {
    if let refusal { throw refusal }
    notices.append(Push(token: token, environment: environment, device: .phone))
  }

  struct Push: Equatable {
    let token: String
    let environment: PushEnvironment
    var device = PushDevice.phone
  }
}

/// A relay with a stand-in for Apple and a clock stopped at ``now``.
struct RelayFixture {
  /// The header that stands for the one a trusted proxy sets.
  static let proxyField = HTTPField.Name("Fly-Client-IP")!

  static let now = Date(timeIntervalSince1970: 1_800_000_000)
  static let phone = RelayRegistration(
    pushToken: "0a1b2c",
    alertToken: "3d4e5f",
    environment: .development
  )

  let apple = FakeApple()
  let sealer = GrantSealer(key: Data(repeating: 1, count: GrantSealer.keyByteCount))
  let registrationsPerHour: Int
  let ringsPerHour: Int
  let ringsPerNetworkPerHour: Int
  let trustsProxy: Bool

  var server: RelayServer {
    let hour: TimeInterval = 3_600
    return RelayServer(
      sealer: sealer,
      apple: apple,
      clientAddressField: trustsProxy ? Self.proxyField : nil,
      limits: RelayLimits(
        registrations: RateLimiter(limit: registrationsPerHour, window: hour),
        rings: PushLimits(
          perToken: RateLimiter(limit: ringsPerHour, window: hour),
          perNetwork: RateLimiter(limit: ringsPerNetworkPerHour, window: hour)
        ),
        notices: .hourly(120)
      ),
      now: { Self.now }
    )
  }

  init(
    registrationsPerHour: Int = 60,
    ringsPerHour: Int = 30,
    ringsPerNetworkPerHour: Int = 120,
    trustsProxy: Bool = true
  ) {
    self.registrationsPerHour = registrationsPerHour
    self.ringsPerHour = ringsPerHour
    self.ringsPerNetworkPerHour = ringsPerNetworkPerHour
    self.trustsProxy = trustsProxy
  }

  /// A grant sealed some time before ``now``.
  func grant(
    for phone: RelayRegistration = phone,
    sealedAgo age: TimeInterval = 0
  ) throws -> String {
    try sealer.seal(phone, at: Self.now.addingTimeInterval(-age)).sealed
  }

  func ring(with grant: String) -> RelayRing {
    RelayRing(grant: grant, announcement: CallAnnouncement(call: UUID(), caller: "PhoneIO"))
  }

  /// Talks to the relay as a phone or a helper would.
  func exchange<Answer: Sendable>(
    _ requests: @escaping @Sendable (any TestClientProtocol) async throws -> Answer
  ) async throws -> Answer {
    try await Application(router: server.router()).test(.router, requests)
  }
}

extension TestClientProtocol {
  /// - Parameter address: Where the header a proxy sets says the request came from, if it is there.
  func post(
    _ path: String,
    _ body: some Encodable,
    from address: String? = nil
  ) async throws -> TestResponse {
    var headers: HTTPFields = [.contentType: "application/json"]
    if let address { headers[RelayFixture.proxyField] = address }
    return try await execute(
      uri: "/\(path)",
      method: .post,
      headers: headers,
      body: ByteBuffer(bytes: try RelayCoding.encoder.encode(body))
    )
  }
}

extension TestResponse {
  func decoded<Answer: Decodable>(as _: Answer.Type) throws -> Answer {
    try RelayCoding.decoder.decode(Answer.self, from: Data(body.readableBytesView))
  }
}
