import APNS
import APNSCore
import Crypto
import Foundation
public import PhoneIORelayProtocol

/// Why Apple did not take a push.
public enum ApplePushError: Error, Equatable {
  /// Apple no longer serves the token: the app was removed, or the token is not one of its own.
  case phoneGone

  /// Apple turned the push down, for the reason it gave.
  case refused(reason: String)
}

/// Sends pushes to phones through Apple.
public protocol ApplePushing: Sendable {
  func ring(
    _ announcement: CallAnnouncement,
    token: String,
    environment: PushEnvironment,
    device: PushDevice
  ) async throws(ApplePushError)

  func notify(
    _ notice: RelayNotice,
    token: String,
    environment: PushEnvironment
  ) async throws(ApplePushError)
}

/// The key that signs pushes for the phone app.
public struct PushKey: Sendable {
  /// The key file's text.
  public let pem: String

  /// The 10-character identifier of the key.
  public let keyIdentifier: String

  public let teamIdentifier: String

  public init(pem: String, keyIdentifier: String, teamIdentifier: String) {
    self.pem = pem
    self.keyIdentifier = keyIdentifier
    self.teamIdentifier = teamIdentifier
  }
}

/// Sends pushes straight to Apple's two push services.
public actor ApplePushService: ApplePushing {
  private typealias Client = APNSClient<JSONDecoder, JSONEncoder>

  private static let goneReasons: Set<APNSError.ErrorReason> = [.unregistered, .badDeviceToken]

  private let key: PushKey
  private var development: Client
  private var production: Client
  private let appIdentifier: String

  /// - Parameters:
  ///   - key: The push key of the team that signs the phone app.
  ///   - appIdentifier: The phone app's bundle identifier.
  /// - Throws: An error when the key's text is not a private key.
  public init(key: PushKey, appIdentifier: String) throws {
    self.key = key
    development = try Self.client(for: .development, key: key)
    production = try Self.client(for: .production, key: key)
    self.appIdentifier = appIdentifier
  }

  private static func client(for environment: APNSEnvironment, key: PushKey) throws -> Client {
    APNSClient(
      configuration: .init(
        authenticationMethod: .jwt(
          privateKey: try .init(pemRepresentation: key.pem),
          keyIdentifier: key.keyIdentifier,
          teamIdentifier: key.teamIdentifier
        ),
        environment: environment
      ),
      responseDecoder: JSONDecoder(),
      requestEncoder: JSONEncoder()
    )
  }

  private static func pushError(for error: APNSError) -> ApplePushError {
    guard let reason = error.reason else { return .refused(reason: "HTTP \(error.responseStatus)") }
    return goneReasons.contains(reason) ? .phoneGone : .refused(reason: reason.reason)
  }

  public func ring(
    _ announcement: CallAnnouncement,
    token: String,
    environment: PushEnvironment,
    device: PushDevice
  ) async throws(ApplePushError) {
    let appIdentifier = device.appIdentifier(besidePhoneApp: appIdentifier)
    try await sending(to: environment) { client in
      try await client.sendVoIPNotification(
        .init(priority: .immediately, appID: appIdentifier, payload: announcement),
        deviceToken: token
      )
    }
  }

  public func notify(
    _ notice: RelayNotice,
    token: String,
    environment: PushEnvironment
  ) async throws(ApplePushError) {
    let notification = notification(for: notice)
    try await sending(to: environment) { client in
      try await client.sendAlertNotification(notification, deviceToken: token)
    }
  }

  /// Closes the connections to Apple.
  public func shutdown() async {
    try? await development.shutdown()
    try? await production.shutdown()
  }

  private func client(for environment: PushEnvironment) -> Client {
    switch environment {
      case .development: development
      case .production: production
    }
  }

  /// Replaces the client for a service with one that signs a new token, and closes the old one.
  ///
  /// A client ages its token by a clock that stands still while the machine is suspended, so a
  /// machine that wakes after an hour still holds a token Apple takes to be expired.
  private func renewedClient(for environment: PushEnvironment) async throws -> Client {
    let stale = client(for: environment)
    let fresh: Client
    switch environment {
      case .development:
        fresh = try Self.client(for: .development, key: key)
        development = fresh
      case .production:
        fresh = try Self.client(for: .production, key: key)
        production = fresh
    }
    try? await stale.shutdown()
    return fresh
  }

  private func notification(for notice: RelayNotice) -> APNSAlertNotification<[String: String]> {
    var notification = APNSAlertNotification(
      alert: .init(title: .raw(notice.title), body: .raw(notice.body)),
      expiration: .none,
      priority: .immediately,
      topic: appIdentifier,
      payload: [PhoneAlert.sessionField: notice.session],
      sound: .default,
      category: notice.offersCallBack ? PhoneAlert.callBackCategory : nil
    )
    notification.collapseID = notice.session
    return notification
  }

  /// Sends a push, once more with a new token when Apple says the client's token has expired.
  private func sending(
    to environment: PushEnvironment,
    _ send: (Client) async throws -> APNSResponse
  ) async throws(ApplePushError) {
    do {
      do {
        _ = try await send(client(for: environment))
      } catch let error as APNSError where error.reason == .expiredProviderToken {
        _ = try await send(try await renewedClient(for: environment))
      }
    } catch let error as APNSError {
      throw Self.pushError(for: error)
    } catch {
      throw .refused(reason: String(describing: type(of: error)))
    }
  }
}
