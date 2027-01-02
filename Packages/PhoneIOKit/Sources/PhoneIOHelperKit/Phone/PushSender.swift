import APNS
import APNSCore
import CryptoKit
public import Foundation
public import PhoneIOCore

/// Makes the paired phone ring.
public protocol PushSending: Sendable {
  func ring(
    _ announcement: CallAnnouncement,
    phone: PhoneRegistration,
    handset: Handset
  ) async throws
}

/// Why the phone could not be rung.
public enum PushError: LocalizedError, Equatable {
  case notConfigured
  case noPhone
  case rejected(reason: String)

  /// The helper has neither the phone's push token nor a grant that the relay still honors.
  case notRegistered

  /// Apple no longer delivers to the phone's app.
  case phoneGone

  case relayRefused(reason: String)

  public var errorDescription: String? {
    String(localized: "Couldn’t reach the phone.", bundle: .module)
  }

  public var failureReason: String? {
    switch self {
      case .notConfigured:
        String(localized: "No push key has been imported.", bundle: .module)
      case .noPhone:
        String(
          localized: "No phone is paired, or it has not registered for calls.",
          bundle: .module
        )
      case .rejected(let reason):
        String(localized: "Apple’s push service refused the request: \(reason)", bundle: .module)
      case .notRegistered:
        String(
          localized: "The phone hasn’t registered for calls, or its registration has lapsed.",
          bundle: .module
        )
      case .phoneGone:
        String(localized: "Apple no longer delivers to PhoneIO on the phone.", bundle: .module)
      case .relayRefused(let reason):
        String(localized: "The relay refused the request: \(reason)", bundle: .module)
    }
  }

  public var recoverySuggestion: String? {
    switch self {
      case .notConfigured:
        String(localized: "Run “phoneio keys push” with your APNs key.", bundle: .module)
      case .noPhone:
        String(localized: "Run “phoneio pair” and open the link on the phone.", bundle: .module)
      case .notRegistered:
        String(
          localized: "Open PhoneIO on the iPhone while it can reach this Mac.",
          bundle: .module
        )
      case .phoneGone:
        String(
          localized: "Open PhoneIO on the iPhone. If the app was removed, pair again.",
          bundle: .module
        )
      case .rejected, .relayRefused: nil
    }
  }
}

/// Rings and notifies the phone with pushes sent straight to Apple.
struct ApplePushSender: PushSending, PhoneNotifying {
  private let settings: SettingsStore
  private let secrets: any SecretStore

  init(settings: SettingsStore, secrets: any SecretStore) {
    self.settings = settings
    self.secrets = secrets
  }

  func ring(
    _ announcement: CallAnnouncement,
    phone: PhoneRegistration,
    handset: Handset
  ) async throws {
    guard let token = phone.pushToken else { throw PushError.noPhone }
    try await withClient { client, appIdentifier in
      let appID = handset.pushDevice.appIdentifier(besidePhoneApp: appIdentifier)
      try await client.sendVoIPNotification(
        .init(priority: .immediately, appID: appID, payload: announcement),
        deviceToken: token
      )
    }
  }

  func notify(_ notice: PhoneNotice, phone: PhoneRegistration) async throws {
    guard let token = phone.alertToken else { throw PushError.noPhone }
    try await withClient { client, appIdentifier in
      var notification = APNSAlertNotification(
        alert: .init(title: .raw(notice.title), body: .raw(notice.body)),
        expiration: .none,
        priority: .immediately,
        topic: appIdentifier,
        payload: [PhoneRegistration.Alert.sessionField: notice.session.description],
        sound: .default,
        category: notice.offersCallBack ? PhoneRegistration.Alert.callBackCategory : nil
      )
      notification.collapseID = notice.session.description
      try await client.sendAlertNotification(notification, deviceToken: token)
    }
  }

  /// Sends through a client made for the imported push key, and shuts the client down after.
  private func withClient(
    send: (APNSClient<JSONDecoder, JSONEncoder>, _ appIdentifier: String) async throws -> Void
  ) async throws {
    guard let push = await settings.settings.push, let key = try secrets.read(.pushKey) else {
      throw PushError.notConfigured
    }
    let client = APNSClient(
      configuration: .init(
        authenticationMethod: .jwt(
          privateKey: try .init(pemRepresentation: key),
          keyIdentifier: push.keyIdentifier,
          teamIdentifier: push.teamIdentifier
        ),
        environment: push.isProduction ? .production : .development
      ),
      responseDecoder: JSONDecoder(),
      requestEncoder: JSONEncoder()
    )
    do {
      try await send(client, push.appIdentifier)
      try await client.shutdown()
    } catch {
      try? await client.shutdown()
      guard let refusal = error as? APNSError else { throw error }
      throw PushError.rejected(reason: refusal.reason?.reason ?? String(describing: refusal))
    }
  }
}

extension Error {
  /// Whether a ring that failed this way never started, so that its turn is worth ringing about
  /// later: a call was in the way, or there was no phone to send the ring to.
  var leavesTurnToRingLater: Bool {
    switch self as? PushError {
      case .noPhone, .notRegistered: true
      default: self is CallError
    }
  }
}
