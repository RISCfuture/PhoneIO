public import Foundation

/// Publishes the phone link to the person's own devices through Tailscale.
public struct Tailscale: DirectPathPublishing {
  /// The HTTPS port of this Mac's tailnet name that carries the phone link.
  public static let servedPort = 8443

  private static let commandName = "tailscale"
  private static let queryTimeout: Duration = .seconds(5)
  private static let serveTimeout: Duration = .seconds(15)
  private static let appBinary = URL(
    filePath: "/Applications/Tailscale.app/Contents/MacOS/Tailscale"
  )

  private let executable: URL?

  public init() {
    self.init(
      executable: CommandLineTools.find(Self.commandName)
        ?? (FileManager.default.isExecutableFile(atPath: Self.appBinary.path)
          ? Self.appBinary : nil)
    )
  }

  /// - Parameter executable: The `tailscale` command; `nil` when there is none.
  init(executable: URL?) {
    self.executable = executable
  }

  private static func target(_ loopbackPort: Int) -> String {
    "http://127.0.0.1:\(loopbackPort)"
  }

  /// Serves a loopback port to the tailnet over HTTPS, if it isn't served already, and names
  /// where the phone reaches it.
  ///
  /// - Returns: The WebSocket address of `path` on this Mac's tailnet name.
  /// - Throws: ``TailscaleError``, as when Tailscale is missing or not connected, or when the
  ///   HTTPS port already serves something else, which is left as it is.
  public func publish(loopbackPort: Int, path: String) async throws -> URL {
    let name = try await machineName()
    let target = Self.target(loopbackPort)
    let served = try await run(["serve", "status", "--json"], timeout: Self.queryTimeout)
    let isPortServed = served.contains(":\(Self.servedPort)")
    if !(isPortServed && served.contains(target)) {
      guard !isPortServed else { throw TailscaleError.portInUse }
      try await run(
        ["serve", "--bg", "--https=\(Self.servedPort)", target],
        timeout: Self.serveTimeout
      )
    }
    guard let url = URL(string: "wss://\(name):\(Self.servedPort)/\(path)") else {
      throw TailscaleError.notConnected
    }
    return url
  }

  /// Stops serving the HTTPS port, provided all it serves is this loopback port.
  ///
  /// Does nothing without a `tailscale` command, or when the HTTPS port serves something else,
  /// which is left as it is.
  ///
  /// - Throws: ``TailscaleError/failed(_:)`` when `tailscale` cannot say what it serves or cannot
  ///   stop.
  public func unpublish(loopbackPort: Int) async throws {
    guard executable != nil else { return }
    let served = try JSONDecoder().decode(
      ServeStatus.self,
      from: Data(try await run(["serve", "status", "--json"], timeout: Self.queryTimeout).utf8)
    )
    guard served.servesOnly(Self.target(loopbackPort), onPort: Self.servedPort) else { return }
    try await run(["serve", "--https=\(Self.servedPort)", "off"], timeout: Self.serveTimeout)
  }

  private func machineName() async throws -> String {
    let status = try JSONDecoder().decode(
      Status.self,
      from: Data(try await run(["status", "--json"], timeout: Self.queryTimeout).utf8)
    )
    guard status.backendState == "Running", let name = status.this.dnsName, !name.isEmpty else {
      throw TailscaleError.notConnected
    }
    return name.hasSuffix(".") ? String(name.dropLast()) : name
  }

  @discardableResult
  private func run(_ arguments: [String], timeout: Duration? = nil) async throws -> String {
    guard let executable else { throw TailscaleError.notInstalled }
    let output = try await ChildProcess.run(executable, arguments: arguments, timeout: timeout)
    guard output.status == 0 else {
      throw TailscaleError.failed(output.text.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    return output.text
  }

  /// What `tailscale serve status --json` says is served to the tailnet over HTTP.
  private struct ServeStatus: Decodable {
    /// The web servers, each under its name and port.
    let web: [String: WebServer]?

    func servesOnly(_ target: String, onPort port: Int) -> Bool {
      let servers = (web ?? [:]).filter { $0.key.hasSuffix(":\(port)") }.values
      return !servers.isEmpty
        && servers.allSatisfy { $0.handlers?.values.map(\.proxy) == [target] }
    }

    enum CodingKeys: String, CodingKey {
      case web = "Web"
    }

    struct WebServer: Decodable {
      let handlers: [String: Handler]?

      enum CodingKeys: String, CodingKey {
        case handlers = "Handlers"
      }
    }

    struct Handler: Decodable {
      let proxy: String?

      enum CodingKeys: String, CodingKey {
        case proxy = "Proxy"
      }
    }
  }

  private struct Status: Decodable {
    let backendState: String
    let this: Machine

    enum CodingKeys: String, CodingKey {
      case backendState = "BackendState"
      case this = "Self"
    }

    struct Machine: Decodable {
      let dnsName: String?

      enum CodingKeys: String, CodingKey {
        case dnsName = "DNSName"
      }
    }
  }
}

// periphery:ignore - thrown by the kit’s public functions, whose callers may name it
/// Why Tailscale could not carry the phone link.
public enum TailscaleError: LocalizedError, Equatable {
  case notInstalled
  case notConnected

  /// The port the phone link is served on already serves something else to the tailnet.
  case portInUse

  case failed(String)

  public var errorDescription: String? {
    String(localized: "Couldn’t publish the phone link through Tailscale.", bundle: .module)
  }

  public var failureReason: String? {
    switch self {
      case .notInstalled: String(localized: "The tailscale command wasn’t found.", bundle: .module)
      case .notConnected:
        String(localized: "Tailscale isn’t connected on this Mac.", bundle: .module)
      case .portInUse:
        String(
          localized: "Tailscale already serves something else on port \(Tailscale.servedPort).",
          bundle: .module
        )
      case .failed(let output): output
    }
  }
}
