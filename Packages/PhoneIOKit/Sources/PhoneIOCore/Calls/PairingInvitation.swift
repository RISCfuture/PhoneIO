public import Foundation

/// What a phone needs to reach and authenticate to one Mac's helper; carried by the pairing QR code.
public struct PairingInvitation: Codable, Sendable, Equatable {
  private static let scheme = "phoneio"
  private static let host = "pair"

  /// The WebSocket address at which the phone reaches the helper's link directly, as through
  /// Tailscale; absent when the Mac publishes none.
  public let endpoint: URL?

  /// The relay that carries the link when the phone can't reach the Mac directly; absent for the
  /// standard one.
  public let relay: URL?

  /// The relay that carries the link when the phone can't reach the Mac directly.
  public var linkRelay: URL { relay ?? Relay.standard }

  /// The shared secret every connection presents.
  public let token: String

  /// The Mac's name, for display.
  public let macName: String

  /// The invitation as a link the phone's camera opens in the app.
  public var url: URL {
    var components = URLComponents()
    components.scheme = Self.scheme
    components.host = Self.host
    components.queryItems = [
      endpoint.map { URLQueryItem(name: Field.endpoint.rawValue, value: $0.absoluteString) },
      relay.map { URLQueryItem(name: Field.relay.rawValue, value: $0.absoluteString) },
      URLQueryItem(name: Field.token.rawValue, value: token),
      URLQueryItem(name: Field.macName.rawValue, value: macName)
    ].compactMap(\.self)
    guard let url = components.url else {
      preconditionFailure("A pairing link is always a valid URL")
    }
    return url
  }

  public init(endpoint: URL?, token: String, macName: String, relay: URL? = nil) {
    self.endpoint = endpoint
    self.token = token
    self.macName = macName
    self.relay = relay
  }

  /// Reads an invitation from a pairing link.
  ///
  /// - Throws: ``PairingError/notAPairingLink`` when the link is not one this app made.
  public init(url: URL) throws(PairingError) {
    guard
      let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
      components.scheme == Self.scheme, components.host == Self.host,
      let token = components.value(of: .token), !token.isEmpty,
      let endpoint = Self.address(components.value(of: .endpoint), schemes: ["ws", "wss"]),
      let relay = Self.address(components.value(of: .relay), schemes: ["https", "http"])
    else { throw .notAPairingLink }
    self.init(
      endpoint: endpoint,
      token: token,
      macName: components.value(of: .macName) ?? "",
      relay: relay
    )
  }

  /// Reads an address a pairing link may leave out.
  ///
  /// - Returns: The address, `.some(nil)` when the link gives none, and `nil` when what it gives
  ///   is not an address of one of `schemes`.
  private static func address(_ text: String?, schemes: Set<String>) -> URL?? {
    guard let text else { return .some(nil) }
    guard let url = URL(string: text), let scheme = url.scheme, schemes.contains(scheme) else {
      return nil
    }
    return url
  }

  /// The same pairing, with the Mac reached directly at `endpoint`, if anywhere, and through
  /// `relay` otherwise, which is the standard one when `nil`.
  public func reached(directlyAt endpoint: URL?, through relay: URL?) -> Self {
    .init(endpoint: endpoint, token: token, macName: macName, relay: relay)
  }

  fileprivate enum Field: String {
    case endpoint
    case relay
    case token
    case macName = "name"
  }
}

extension URLComponents {
  fileprivate func value(of field: PairingInvitation.Field) -> String? {
    queryItems?.first { $0.name == field.rawValue }?.value
  }
}

/// A failure to pair a phone with a Mac.
public enum PairingError: LocalizedError, Sendable {
  case notAPairingLink

  public var errorDescription: String? {
    String(localized: "Couldn’t pair with the Mac.", bundle: .module)
  }

  public var failureReason: String? {
    String(localized: "The link is not a PhoneIO pairing link.", bundle: .module)
  }

  public var recoverySuggestion: String? {
    String(localized: "Run “phoneio pair” on the Mac and scan the code it shows.", bundle: .module)
  }
}
