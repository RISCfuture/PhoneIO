import Foundation
import OSLog
import PhoneIOCore

/// Obtains a relay’s grant for this phone’s push tokens and keeps it for as long as the app runs.
final class RelayEnrollment {
  private static let log = Logger(subsystem: "codes.tim.PhoneIO", category: "relay")
  private static let grantLifetime: TimeInterval = 30 * 24 * 60 * 60

  /// Called when the relay issues a grant.
  var onGrant: () -> Void = {}

  private let requestGrant: (URL, RelayRegistration) async throws -> RelayGrant
  private var relay: URL?
  private var issued: (request: Request, grant: RelayGrant)?
  private var pending: (request: Request, task: Task<Void, Never>)?

  init(requestGrant: @escaping (URL, RelayRegistration) async throws -> RelayGrant) {
    self.requestGrant = requestGrant
  }

  static func post(_ registration: RelayRegistration, to relay: URL) async throws -> RelayGrant {
    var request = URLRequest(url: relay.appending(path: Relay.registrationsPath))
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try RelayCoding.encoder.encode(registration)
    let (data, response) = try await URLSession.shared.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
      throw URLError(.badServerResponse)
    }
    return try RelayCoding.decoder.decode(RelayGrant.self, from: data)
  }

  func use(_ relay: URL) {
    self.relay = relay
  }

  /// Stops asking the relay for grants, keeping the one it issued in case it is named again.
  func leaveRelay() {
    relay = nil
  }

  /// Forgets the relay and its grant.
  func reset() {
    pending?.task.cancel()
    (relay, issued, pending) = (nil, nil, nil)
  }

  /// The grant the current relay issued for these tokens, if it has issued one.
  func grant(for registration: RelayRegistration) -> RelayGrant? {
    guard let issued, issued.request == request(for: registration) else { return nil }
    return issued.grant
  }

  /// Asks the current relay for a grant, unless one in hand or on its way will do.
  func enroll(_ registration: RelayRegistration) {
    guard let request = request(for: registration), request != pending?.request,
      !hasFreshGrant(for: registration)
    else { return }
    pending?.task.cancel()
    pending = (request, Task { await fulfill(request) })
  }

  /// What to ask of the current relay; `nil` without a relay or a token to ask about.
  private func request(for registration: RelayRegistration) -> Request? {
    guard let relay, registration.pushToken != nil || registration.alertToken != nil else {
      return nil
    }
    return Request(relay: relay, registration: registration)
  }

  private func hasFreshGrant(for registration: RelayRegistration) -> Bool {
    guard let grant = grant(for: registration) else { return false }
    return grant.expires.timeIntervalSinceNow > Self.grantLifetime / 2
  }

  private func fulfill(_ request: Request) async {
    do {
      let grant = try await requestGrant(request.relay, request.registration)
      guard !Task.isCancelled else { return }
      (issued, pending) = ((request, grant), nil)
      onGrant()
    } catch {
      guard !Task.isCancelled else { return }
      pending = nil
      Self.log.error(
        "Couldn’t register with the relay: \(error.localizedDescription, privacy: .public)"
      )
    }
  }

  private struct Request: Equatable {
    let relay: URL
    let registration: RelayRegistration
  }
}
