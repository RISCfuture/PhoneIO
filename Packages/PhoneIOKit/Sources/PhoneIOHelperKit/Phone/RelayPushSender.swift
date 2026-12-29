import Foundation
public import PhoneIOCore

/// Rings and notifies the phone through a relay, which holds the push key.
struct RelayPushSender: PushSending, PhoneNotifying {
  typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

  private static let timeout: TimeInterval = 15

  private let settings: SettingsStore
  private let transport: Transport

  init(settings: SettingsStore) {
    self.init(settings: settings) { try await URLSession.shared.data(for: $0) }
  }

  init(settings: SettingsStore, transport: @escaping Transport) {
    self.settings = settings
    self.transport = transport
  }

  func ring(_ announcement: CallAnnouncement, phone: PhoneRegistration) async throws {
    let ring = RelayRing(grant: try grant(of: phone), announcement: announcement)
    try await post(ring, to: Relay.ringsPath, for: phone)
  }

  func notify(_ notice: PhoneNotice, phone: PhoneRegistration) async throws {
    let notice = RelayNotice(
      grant: try grant(of: phone),
      title: notice.title,
      body: notice.body,
      session: notice.session.description,
      offersCallBack: notice.offersCallBack
    )
    try await post(notice, to: Relay.noticesPath, for: phone)
  }

  private func grant(of phone: PhoneRegistration) throws -> String {
    guard let grant = phone.relayGrant else { throw PushError.notRegisteredWithRelay }
    return grant.sealed
  }

  private func post(_ body: some Encodable, to path: String, for phone: PhoneRegistration)
    async throws
  {
    guard let relay = await settings.settings.relay else { throw PushError.notConfigured }
    var request = URLRequest(url: relay.appending(path: path), timeoutInterval: Self.timeout)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try RelayCoding.encoder.encode(body)
    let (data, response) = try await transport(request)
    try await settle(RelayAnswer(data: data, response: response), for: phone)
  }

  /// Keeps what a relay's answer says about the phone, and throws when the push did not go out.
  private func settle(_ answer: RelayAnswer, for phone: PhoneRegistration) async throws {
    switch answer {
      case .delivered(let renewedGrant):
        if let renewedGrant { try await replace(phone, with: phone.with(grant: renewedGrant)) }
      case .grantRefused:
        try await replace(phone, with: phone.with(grant: nil))
        throw PushError.notRegisteredWithRelay
      case .phoneGone:
        try await replace(phone, with: PhoneRegistration(name: phone.name, pushToken: nil))
        throw PushError.phoneGone
      case .refused(let reason):
        throw PushError.relayRefused(reason: reason)
    }
  }

  /// Saves what the relay's answer changed about the phone, unless the phone has registered anew
  /// since the push was sent.
  private func replace(_ phone: PhoneRegistration, with changed: PhoneRegistration) async throws {
    try await settings.update { settings in
      if settings.phone == phone { settings.phone = changed }
    }
  }
}

/// What a relay said in answer to a ring or a notification.
private enum RelayAnswer {
  case delivered(renewedGrant: RelayGrant?)

  /// The relay does not honor the grant: it has expired, or another relay sealed it.
  case grantRefused

  /// Apple no longer delivers to the phone's tokens.
  case phoneGone

  case refused(reason: String)

  init(data: Data, response: URLResponse) {
    switch (response as? HTTPURLResponse)?.statusCode {
      case Status.ok:
        let receipt = try? RelayCoding.decoder.decode(RelayReceipt.self, from: data)
        self = .delivered(renewedGrant: receipt?.renewedGrant)
      case Status.unauthorized: self = .grantRefused
      case Status.gone: self = .phoneGone
      case Status.tooManyRequests:
        self = .refused(
          reason: String(localized: "The phone has been rung too often this hour.", bundle: .module)
        )
      case let status:
        let refusal = try? RelayCoding.decoder.decode(Refusal.self, from: data)
        self = .refused(reason: refusal?.error.message ?? "HTTP \(status ?? 0)")
    }
  }

  private enum Status {
    static let ok = 200
    static let unauthorized = 401
    static let gone = 410
    static let tooManyRequests = 429
  }

  /// The body of a relay's error answer.
  private struct Refusal: Decodable {
    let error: Detail

    struct Detail: Decodable {
      let message: String
    }
  }
}

extension PhoneRegistration {
  /// The same phone holding a different grant, or none.
  func with(grant: RelayGrant?) -> Self {
    .init(name: name, pushToken: pushToken, alertToken: alertToken, relayGrant: grant)
  }

  /// Whether another registration names the same push tokens.
  func hasSameTokens(as other: Self) -> Bool {
    pushToken == other.pushToken && alertToken == other.alertToken
  }
}

/// Rings with the imported push key when there is one, and through a relay otherwise.
struct ConfiguredPushSender: PushSending, PhoneNotifying {
  private let settings: SettingsStore
  private let direct: ApplePushSender
  private let relayed: RelayPushSender

  private var ringer: any PushSending {
    get async { await settings.settings.relay == nil ? direct : relayed }
  }

  private var notifier: any PhoneNotifying {
    get async { await settings.settings.relay == nil ? direct : relayed }
  }

  init(settings: SettingsStore, secrets: any SecretStore) {
    self.settings = settings
    direct = ApplePushSender(settings: settings, secrets: secrets)
    relayed = RelayPushSender(settings: settings)
  }

  func ring(_ announcement: CallAnnouncement, phone: PhoneRegistration) async throws {
    try await ringer.ring(announcement, phone: phone)
  }

  func notify(_ notice: PhoneNotice, phone: PhoneRegistration) async throws {
    try await notifier.notify(notice, phone: phone)
  }
}
