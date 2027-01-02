import AsyncHTTPClient
public import Foundation
import NIOCore
import NIOFoundationCompat
import NIOHTTP1
public import PhoneIOCore

/// Talks to the running helper over its Unix socket.
public struct HelperClient: Sendable {
  private static let responseLimit = 4 << 20
  private static let replyTimeout: Duration = .seconds(90)
  private static let queryTimeout: Duration = .seconds(5)

  /// Fails at once when nothing listens on the socket, so that asking again a moment later can
  /// succeed; a connection left waiting for the socket would hold up every later request.
  private static let http: HTTPClient = {
    var configuration = HTTPClient.Configuration.singletonConfiguration
    configuration.networkFrameworkWaitForConnectivity = false
    return HTTPClient(
      eventLoopGroup: HTTPClient.defaultEventLoopGroup,
      configuration: configuration
    )
  }()

  private let paths: HelperPaths

  /// Whether a helper answers on the socket.
  public var isHelperRunning: Bool {
    get async { (try? await sessions()) != nil }
  }

  public init(paths: HelperPaths = .standard) {
    self.paths = paths
  }

  /// Every live session the helper knows.
  public func sessions() async throws -> [SessionSummary] {
    try await send(HTTPClientRequest(url: url(for: "sessions")), timeout: Self.queryTimeout)
  }

  /// Starts a new turn in a session and reports what became of the instruction.
  public func reply(_ reply: ReplyRequest) async throws -> ReplyResult {
    try await send(
      try request(reply, to: "sessions/reply", method: .POST),
      timeout: Self.replyTimeout
    )
  }
}

// MARK: - Setup and calls

extension HelperClient {
  /// How far the helper's setup has come.
  public func setupStatus() async throws -> SetupStatus {
    try await send(HTTPClientRequest(url: url(for: "setup")), timeout: Self.queryTimeout)
  }

  /// Hands the helper a secret to keep in the Keychain.
  public func store(_ value: String, as secret: Secret) async throws {
    try await submit(SecretValue(value: value), to: "secrets/\(secret.rawValue)", method: .PUT)
  }

  /// Tells the helper which push key and app to ring with.
  public func configurePush(_ push: PushConfiguration) async throws {
    try await submit(push, to: "settings/push", method: .PUT)
  }

  /// Tells the helper to ring through a relay in place of a push key of its own.
  ///
  /// - Parameter address: The relay to use; when `nil`, the standard one.
  public func ringThroughRelay(at address: URL? = nil) async throws {
    try await submit(RelayChoice(address: address), to: "settings/relay", method: .PUT)
  }

  /// An invitation for a phone to pair with.
  ///
  /// - Parameter endpoint: Where the phone will reach the helper directly; when `nil`, wherever
  ///   the helper has found, and through the relay otherwise.
  public func invitation(endpoint: URL? = nil) async throws -> PairingInvitation {
    try await send(
      try request(PairingRequest(endpoint: endpoint), to: "pairing", method: .POST),
      timeout: Self.queryTimeout
    )
  }

  /// Rings the paired phone.
  public func placeCall(about subject: SessionKey? = nil) async throws -> CallPlacement {
    try await send(
      try request(CallRequest(subject: subject), to: "calls", method: .POST),
      timeout: Self.replyTimeout
    )
  }

  /// Places a call the helper answers itself, speaking the lines in turn as the person would.
  public func rehearse(
    about subject: SessionKey? = nil,
    lines: [String],
    isPhoneLocked: Bool = false
  ) async throws -> CallPlacement {
    try await send(
      try request(
        RehearsalRequest(subject: subject, lines: lines, isPhoneLocked: isPhoneLocked),
        to: "rehearsals",
        method: .POST
      ),
      timeout: Self.replyTimeout
    )
  }

  /// What calls have used and cost today, against the daily limit.
  public func spending() async throws -> SpendingSummary {
    try await send(HTTPClientRequest(url: url(for: "spending")), timeout: Self.queryTimeout)
  }

  /// Withdraws the pairing: the paired phone is disconnected and must pair again.
  public func unpair() async throws {
    var request = HTTPClientRequest(url: url(for: "pairing"))
    request.method = .DELETE
    _ = try await execute(request, timeout: Self.queryTimeout)
  }

  /// Has the helper stop publishing the phone link through Tailscale, until it is next asked to
  /// pair a phone or starts afresh.
  public func withdrawDirectPath() async throws {
    var request = HTTPClientRequest(url: url(for: "direct-path"))
    request.method = .DELETE
    _ = try await execute(request, timeout: Self.replyTimeout)
  }

  /// What the helper sees of the person's presence, and what it makes of each waiting session.
  public func awayStatus() async throws -> AwayStatus {
    try await send(HTTPClientRequest(url: url(for: "presence")), timeout: Self.queryTimeout)
  }

  /// Says the person is leaving the Mac, or is back.
  ///
  /// - Returns: The helper's answer, worded for the person.
  public func setLeaving(_ isLeaving: Bool) async throws -> String {
    let answer: PresenceAnswer = try await send(
      try request(PresenceDeclaration(isLeaving: isLeaving), to: "presence", method: .PUT),
      timeout: Self.queryTimeout
    )
    return answer.message
  }

  /// The folders whose sessions and files calls may draw on.
  public func projects() async throws -> [String] {
    try await send(HTTPClientRequest(url: url(for: "projects")), timeout: Self.queryTimeout)
  }

  /// Opts a folder in to calls, or back out.
  ///
  /// - Returns: The folders that are opted in afterwards.
  /// - Throws: ``FolderSharingError`` for a folder that holds too much to share.
  @discardableResult
  public func setProject(_ folder: String, isShared: Bool) async throws -> [String] {
    if isShared { try FolderToShare(folder).check() }
    return try await send(
      try request(ProjectChange(folder: folder, isShared: isShared), to: "projects", method: .PUT),
      timeout: Self.queryTimeout
    )
  }

  /// The call under way, or else the most recent one.
  public func latestCall() async throws -> CallRecord? {
    try await send(HTTPClientRequest(url: url(for: "calls/latest")), timeout: Self.queryTimeout)
  }
}

// MARK: - Transport

extension HelperClient {
  private static var encoder: JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    return encoder
  }

  private static var decoder: JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return decoder
  }

  private func url(for path: String) -> String {
    let socket =
      paths.socket.path.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
    return "http+unix://\(socket)/\(path)"
  }

  private func request(
    _ body: some Encodable,
    to path: String,
    method: HTTPMethod
  ) throws -> HTTPClientRequest {
    var request = HTTPClientRequest(url: url(for: path))
    request.method = method
    request.headers.add(name: "Content-Type", value: "application/json")
    request.body = .bytes(try Self.encoder.encode(body))
    return request
  }

  private func send<Response: Decodable>(
    _ request: HTTPClientRequest,
    timeout: Duration
  ) async throws -> Response {
    let body = try await execute(request, timeout: timeout).body.collect(upTo: Self.responseLimit)
    return try Self.decoder.decode(Response.self, from: body)
  }

  /// Sends a body the helper acknowledges without one of its own.
  private func submit(_ body: some Encodable, to path: String, method: HTTPMethod) async throws {
    _ = try await execute(try request(body, to: path, method: method), timeout: Self.queryTimeout)
  }

  private func execute(
    _ request: HTTPClientRequest,
    timeout: Duration
  ) async throws -> HTTPClientResponse {
    let response: HTTPClientResponse
    do {
      response = try await Self.http.execute(request, timeout: .init(timeout))
    } catch {
      throw HelperClientError.helperNotRunning
    }
    guard (200..<300).contains(Int(response.status.code)) else {
      throw HelperClientError.unexpectedStatus(Int(response.status.code))
    }
    return response
  }
}

/// Why a request to the helper failed.
enum HelperClientError: LocalizedError, Equatable {
  case helperNotRunning
  case unexpectedStatus(Int)

  var errorDescription: String? {
    String(localized: "Couldn’t reach the PhoneIO helper.", bundle: .module)
  }

  var failureReason: String? {
    switch self {
      case .helperNotRunning:
        String(localized: "The helper isn’t running.", bundle: .module)
      case .unexpectedStatus(let status):
        String(
          localized:
            "The helper answered with HTTP status \(status, format: .number.grouping(.never)).",
          bundle: .module
        )
    }
  }

  var recoverySuggestion: String? {
    switch self {
      case .helperNotRunning:
        String(localized: "Open PhoneIO Helper and try again.", bundle: .module)
      case .unexpectedStatus: nil
    }
  }
}
