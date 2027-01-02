import HTTPTypes
import NIOCore

/// Tells which network each request comes from, so that the relay can limit what one network asks.
struct CallerNetworks: Sendable {
  /// Shared by callers whose connection has no address.
  private static let unknown = "unknown"

  /// The header in which a trusted proxy names the client's address, if the relay is behind one.
  let clientAddressField: HTTPField.Name?

  /// The network of the client, as the trusted proxy names it, or else of the connection's far end.
  ///
  /// - Parameters:
  ///   - headers: The request's headers, which a client can fill in as it likes.
  ///   - peer: The far end of the connection the request arrived on.
  func network(of headers: HTTPFields, from peer: SocketAddress?) -> String {
    let client = clientAddressField.flatMap { headers[$0]?.lastAddress }
    return (client ?? peer?.ipAddress)?.network ?? Self.unknown
  }
}

extension String {
  private static let groupsInAddress = 8
  private static let groupsInNetwork = 4

  /// The address at the end of a list, where the nearest proxy adds the one it saw; a client may
  /// have written those before it. `nil` when what is there is not an address.
  fileprivate var lastAddress: String? {
    guard let last = split(separator: ",").last?.trimmingPrefix(while: \.isWhitespace) else {
      return nil
    }
    return try? SocketAddress(ipAddress: String(last), port: 0).ipAddress
  }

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
