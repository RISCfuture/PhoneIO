import Foundation
import PhoneIOCore

/// Carries the phone link through a relay, for a handset that can't reach this Mac directly.
///
/// The helper waits at the relay under a name worked out from the pairing token and the handset. What it and the
/// phone say to each other there is encrypted with keys the relay never holds.
struct RelayLinkServer: Sendable {
  private static let retryDelay: Duration = .seconds(5)
  private static let longestRetryDelay: Duration = .seconds(300)

  /// How long a connection has to last for the relay to count as there.
  private static let settledAfter: Duration = .seconds(60)
  private static let pulseInterval: Duration = .seconds(25)

  let link: PhoneLink
  let secrets: any SecretStore
  let settings: SettingsStore
  var handset = Handset.phone

  /// Waits at the relay whenever a phone is paired, until the task is cancelled, moving when the
  /// pairing or the relay changes. A relay that keeps turning the helper away is tried less and
  /// less often.
  func run() async {
    var delay = Self.retryDelay
    while !Task.isCancelled {
      if let token = try? secrets.read(.pairingToken) {
        let relay = await settings.settings.linkRelay
        let started = ContinuousClock.now
        await wait(at: relay, holding: token)
        let hadSettled = ContinuousClock.now - started >= Self.settledAfter
        let hasMoved = await !isCurrent(relay, token)
        delay = hadSettled || hasMoved ? Self.retryDelay : min(delay * 2, Self.longestRetryDelay)
      } else {
        delay = Self.retryDelay
      }
      try? await Task.sleep(for: delay)
    }
  }

  /// Whether the helper still belongs at `relay`, under the name worked out from `token`.
  private func isCurrent(_ relay: URL, _ token: String) async -> Bool {
    guard (try? secrets.read(.pairingToken)) == token else { return false }
    return await settings.settings.linkRelay == relay
  }

  /// Waits at the relay for the phone until the connection drops, or the pairing or the relay
  /// changes.
  private func wait(at relay: URL, holding token: String) async {
    let secret = LinkSecret(token: token, handset: handset)
    let connection = URLSession.shared.webSocketTask(
      with: Relay.linkAddress(at: relay, channel: secret.channel, role: .helper)
    )
    connection.resume()
    let pulse = Task { await keepAlive(connection, at: relay, holding: token) }
    let watch = Task { await leaveOnChange(connection, at: relay, holding: token) }
    var reception = Reception(
      secret: secret,
      connection: connection,
      link: link,
      handset: handset
    )
    while let message = try? await connection.receive(),
      await reception.takes(message, whilePaired: { (try? secrets.read(.pairingToken)) == token })
    {}
    await reception.seePhoneOut()
    pulse.cancel()
    watch.cancel()
    connection.cancel(with: .goingAway, reason: nil)
  }

  /// Closes the connection once the relay stops answering, or once it is no longer current. The
  /// pairing token can change without any setting changing with it.
  private func keepAlive(
    _ connection: URLSessionWebSocketTask,
    at relay: URL,
    holding token: String
  ) async {
    while (try? await Task.sleep(for: Self.pulseInterval)) != nil {
      let isAnswering = await connection.isAnsweringPing()
      let isWanted = await isCurrent(relay, token)
      if !isAnswering || !isWanted { connection.cancel(with: .goingAway, reason: nil) }
    }
  }

  /// Closes the connection as soon as a settings change leaves it no longer current.
  private func leaveOnChange(
    _ connection: URLSessionWebSocketTask,
    at relay: URL,
    holding token: String
  ) async {
    for await _ in await settings.updates() where await !isCurrent(relay, token) {
      connection.cancel(with: .goingAway, reason: nil)
    }
  }
}

/// What the helper makes of each thing that reaches it at the relay.
private struct Reception {
  let secret: LinkSecret
  let connection: URLSessionWebSocketTask
  let link: PhoneLink
  let handset: Handset

  /// The helper's part in a conversation the phone has yet to open.
  private var handshake: LinkHandshake?

  private var visit: PhoneVisit?

  init(
    secret: LinkSecret,
    connection: URLSessionWebSocketTask,
    link: PhoneLink,
    handset: Handset
  ) {
    self.secret = secret
    self.connection = connection
    self.link = link
    self.handset = handset
  }

  /// - Parameter isPaired: Whether the pairing the helper waits under still stands.
  /// - Returns: Whether to go on waiting at the relay.
  mutating func takes(
    _ message: URLSessionWebSocketTask.Message,
    whilePaired isPaired: () -> Bool
  ) async -> Bool {
    switch message {
      case .string(RelayLinkSignal.joined.rawValue):
        await seePhoneOut()
        guard isPaired() else { return false }
        handshake = LinkHandshake(secret: secret, role: .helper)
      case .string(RelayLinkSignal.left.rawValue): await seePhoneOut()
      case .data(let sealed): return await take(sealed)
      default: break
    }
    return true
  }

  mutating func seePhoneOut() async {
    await visit?.end()
    (visit, handshake) = (nil, nil)
  }

  /// Takes a frame of the conversation under way, or the hello that opens one.
  private mutating func take(_ sealed: Data) async -> Bool {
    if let visit { return await visit.take(sealed) }
    guard let offered = handshake else { return true }
    handshake = nil
    visit = try? await PhoneVisit(
      answering: sealed,
      with: offered,
      over: connection,
      on: link,
      as: handset
    )
    return true
  }
}

/// One conversation with the phone through the relay.
///
/// The phone takes its place on the link only once a frame of its own has opened, which shows it
/// holds the pairing token. Until then nothing it does disturbs a phone that is connected
/// directly.
private actor PhoneVisit {
  private let conversation: SecureLinkConversation
  private let connection: URLSessionWebSocketTask
  private let link: PhoneLink
  private let handset: Handset
  private var seat: (id: Int, writer: Task<Void, Never>)?

  /// Answers the phone's hello.
  init(
    answering hello: Data,
    with handshake: LinkHandshake,
    over connection: URLSessionWebSocketTask,
    on link: PhoneLink,
    as handset: Handset
  ) async throws {
    let channel = try handshake.channel(answering: hello)
    try await connection.send(.data(handshake.hello))
    conversation = SecureLinkConversation(channel: channel, over: connection)
    self.connection = connection
    self.link = link
    self.handset = handset
    try await conversation.send(.pong)
  }

  /// Takes the phone's next frame.
  ///
  /// - Returns: Whether the conversation can go on.
  func take(_ sealed: Data) async -> Bool {
    guard let frame = try? await conversation.open(sealed) else { return false }
    if seat == nil { await sit() }
    switch frame {
      case .message(let text): await link.receive(text, from: handset)
      case .ping: try? await conversation.send(.pong)
      case .pong: break
    }
    return true
  }

  func end() async {
    guard let seat else { return }
    self.seat = nil
    seat.writer.cancel()
    await link.disconnect(seat.id)
  }

  /// Takes the phone's place on the link. When another connection takes that place in turn, the
  /// relay is left, which tells this phone that the helper has moved on.
  private func sit() async {
    let (id, outgoing) = await link.connect(as: handset)
    let (conversation, connection) = (conversation, connection)
    let writer = Task {
      for await message in outgoing {
        guard let text = try? PhoneLinkCoding.encode(message),
          (try? await conversation.send(.message(text))) != nil
        else { break }
      }
      if !Task.isCancelled { connection.cancel(with: .goingAway, reason: nil) }
    }
    seat = (id, writer)
  }
}
