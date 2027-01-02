public import Foundation
public import HTTPTypes
import Hummingbird

/// What is wrong with the environment the relay was started in.
public enum RelayConfigurationError: Error, Equatable, CustomStringConvertible {
  case missing(variable: String)
  case malformed(variable: String)

  public var description: String {
    switch self {
      case .missing(let variable): "The environment variable \(variable) is not set."
      case .malformed(let variable):
        "The environment variable \(variable) is not in the form the relay reads."
    }
  }
}

/// How the relay runs, read from its environment.
public struct RelayConfiguration: Sendable {
  private static let defaultPort = 8080
  private static let defaultAppIdentifier = "codes.tim.PhoneIO"

  /// The TCP port the relay listens on.
  public let port: Int

  /// The phone app's bundle identifier.
  public let appIdentifier: String

  public let pushKey: PushKey

  /// The key new grants are sealed with.
  public let grantKey: Data

  /// Earlier sealing keys, whose grants are honored until they expire.
  public let retiredGrantKeys: [Data]

  /// The header in which a trusted proxy names the address of each client; `nil` when clients
  /// connect to the relay themselves, and such a header is theirs to write.
  public let clientAddressField: HTTPField.Name?

  /// Reads the configuration from environment variables.
  ///
  /// - Throws: A ``RelayConfigurationError`` naming the first variable that is absent or malformed.
  public init(environment: [String: String]) throws(RelayConfigurationError) {
    let variables = Variables(environment)
    port = try variables.number(.port) ?? Self.defaultPort
    appIdentifier = variables.text(.appIdentifier) ?? Self.defaultAppIdentifier
    pushKey = PushKey(
      pem: try variables.required(.pushKey),
      keyIdentifier: try variables.required(.pushKeyIdentifier),
      teamIdentifier: try variables.required(.teamIdentifier)
    )
    guard let grantKey = try variables.keys(.grantKey).first else {
      throw .missing(variable: Variable.grantKey.rawValue)
    }
    self.grantKey = grantKey
    retiredGrantKeys = try variables.keys(.retiredGrantKeys)
    clientAddressField = try variables.fieldName(.clientAddressHeader)
  }

  /// The names of the environment variables the relay reads.
  public enum Variable: String, Sendable {
    case port = "PORT"
    case appIdentifier = "APP_IDENTIFIER"

    /// The text of the push key file.
    case pushKey = "APNS_KEY"

    case pushKeyIdentifier = "APNS_KEY_ID"
    case teamIdentifier = "APNS_TEAM_ID"

    /// The sealing key: 32 random bytes in Base64.
    case grantKey = "GRANT_KEY"

    /// Earlier sealing keys in Base64, separated by commas.
    case retiredGrantKeys = "GRANT_KEYS_RETIRED"

    /// The header in which the proxy in front of the relay names each client's address, which it
    /// must set itself whatever the client sent.
    case clientAddressHeader = "CLIENT_ADDRESS_HEADER"
  }

  private struct Variables {
    private let environment: [String: String]

    init(_ environment: [String: String]) {
      self.environment = environment
    }

    func text(_ variable: Variable) -> String? {
      environment[variable.rawValue].flatMap { $0.isEmpty ? nil : $0 }
    }

    func required(_ variable: Variable) throws(RelayConfigurationError) -> String {
      guard let text = text(variable) else { throw .missing(variable: variable.rawValue) }
      return text
    }

    func number(_ variable: Variable) throws(RelayConfigurationError) -> Int? {
      guard let text = text(variable) else { return nil }
      guard let number = Int(text) else { throw .malformed(variable: variable.rawValue) }
      return number
    }

    func fieldName(_ variable: Variable) throws(RelayConfigurationError) -> HTTPField.Name? {
      guard let text = text(variable) else { return nil }
      guard let name = HTTPField.Name(text) else { throw .malformed(variable: variable.rawValue) }
      return name
    }

    func keys(_ variable: Variable) throws(RelayConfigurationError) -> [Data] {
      try (text(variable) ?? "").split(separator: ",").map { text throws(RelayConfigurationError) in
        guard let key = Data(base64Encoded: String(text)), key.count == GrantSealer.keyByteCount
        else { throw .malformed(variable: variable.rawValue) }
        return key
      }
    }
  }
}

/// The relay as it runs for real.
public struct RelayService: Sendable {
  private let configuration: RelayConfiguration

  public init(configuration: RelayConfiguration) {
    self.configuration = configuration
  }

  /// Serves until the process is told to stop.
  public func run() async throws {
    let apple = try ApplePushService(
      key: configuration.pushKey,
      appIdentifier: configuration.appIdentifier
    )
    let server = RelayServer(
      sealer: GrantSealer(
        key: configuration.grantKey,
        retiredKeys: configuration.retiredGrantKeys
      ),
      apple: apple,
      clientAddressField: configuration.clientAddressField
    )
    let application = server.application(
      listeningAt: .hostname("0.0.0.0", port: configuration.port)
    )
    do {
      try await application.runService()
    } catch {
      await apple.shutdown()
      throw error
    }
    await apple.shutdown()
  }
}
