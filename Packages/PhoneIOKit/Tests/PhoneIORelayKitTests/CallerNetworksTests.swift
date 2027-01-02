import Foundation
import HTTPTypes
import Hummingbird
import HummingbirdTesting
import NIOCore
import Testing

@testable import PhoneIORelayKit

struct `Telling callers apart` {
  /// The networks of this machine talking to itself over IPv4 and IPv6.
  private static let loopbacks = ["127.0.0.1", "0:0:0:0"]

  private static let trusting = CallerNetworks(clientAddressField: RelayFixture.proxyField)
  private static let direct = CallerNetworks(clientAddressField: nil)

  private static func peer(_ address: String) throws -> SocketAddress {
    try SocketAddress(ipAddress: address, port: 50_000)
  }

  @Test
  func `goes by the far end of the connection, whatever the headers say`() throws {
    let forged: HTTPFields = [RelayFixture.proxyField: "198.51.100.7"]

    #expect(Self.direct.network(of: forged, from: try Self.peer("192.0.2.1")) == "192.0.2.1")
    #expect(
      Self.direct.network(of: forged, from: try Self.peer("2001:db8:1:2::1"))
        == Self.direct.network(of: [:], from: try Self.peer("2001:db8:1:2:ffff::9"))
    )
  }

  @Test(arguments: [
    ("198.51.100.7", "198.51.100.7"),
    ("203.0.113.9, 198.51.100.7", "198.51.100.7"),
    ("2001:db8:1:2::1", "2001:db8:1:2"),
    ("not an address", "192.0.2.1"),
    ("", "192.0.2.1")
  ])
  func `goes by the address a trusted proxy added last, or the proxy's own without one`(
    header: String,
    network: String
  ) throws {
    let headers: HTTPFields = [RelayFixture.proxyField: header]

    #expect(Self.trusting.network(of: headers, from: try Self.peer("192.0.2.1")) == network)
  }

  @Test
  func `knows the far end of a real connection`() async throws {
    let server = RelayFixture(trustsProxy: false).server
    let router = Router(context: RelayRequestContext.self)
    router.get("network") { server.network(of: $0, in: $1) }

    let network = try await Application(router: router).test(.live) { client in
      String(buffer: try await client.execute(uri: "/network", method: .get).body)
    }

    #expect(Self.loopbacks.contains(network))
  }

  @Test
  func `reads the proxy's header from the environment, and trusts none without it`() throws {
    var environment = [
      "APNS_KEY": "key",
      "APNS_KEY_ID": "KEY",
      "APNS_TEAM_ID": "TEAM",
      "GRANT_KEY": Data(repeating: 1, count: GrantSealer.keyByteCount).base64EncodedString()
    ]
    #expect(try RelayConfiguration(environment: environment).clientAddressField == nil)

    environment["CLIENT_ADDRESS_HEADER"] = "Fly-Client-IP"
    #expect(
      try RelayConfiguration(environment: environment).clientAddressField
        == RelayFixture.proxyField
    )

    environment["CLIENT_ADDRESS_HEADER"] = "not a header"
    #expect(throws: RelayConfigurationError.malformed(variable: "CLIENT_ADDRESS_HEADER")) {
      try RelayConfiguration(environment: environment)
    }
  }
}
