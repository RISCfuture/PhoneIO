public import Foundation

/// A conversation's keys together with the connection to the relay that carries it.
public actor SecureLinkConversation {
  private var channel: SecureLinkChannel
  private let connection: URLSessionWebSocketTask

  /// - Parameters:
  ///   - channel: The keys the two ends agreed on.
  ///   - connection: The connection to the relay the two ends meet at.
  public init(channel: SecureLinkChannel, over connection: URLSessionWebSocketTask) {
    self.channel = channel
    self.connection = connection
  }

  /// Seals a frame and sends it. Frames go out in the order they are sealed.
  public func send(_ frame: LinkFrame) async throws {
    let sealed = try channel.seal(frame)
    try await withCheckedThrowingContinuation { (sent: CheckedContinuation<Void, any Error>) in
      connection.send(.data(sealed)) { error in
        if let error { sent.resume(throwing: error) } else { sent.resume() }
      }
    }
  }

  /// Opens the next frame from the other end.
  public func open(_ sealed: Data) throws(LinkSecurityError) -> LinkFrame {
    try channel.open(sealed)
  }
}

/// The phone's end of a link to its helper through a relay.
public actor PhoneRelayLink {
  private let secret: LinkSecret
  private let connection: URLSessionWebSocketTask
  private var conversation: SecureLinkConversation?
  private var awaitingPong: [@Sendable () -> Void] = []

  /// - Parameters:
  ///   - relay: The relay both ends meet at.
  ///   - secret: What pairing left the phone and the helper sharing.
  ///   - session: What makes the connection.
  public init(relay: URL, secret: LinkSecret, session: URLSession = .shared) {
    self.secret = secret
    connection = session.webSocketTask(
      with: Relay.linkAddress(at: relay, channel: secret.channel, role: .phone)
    )
  }

  /// Starts connecting to the relay.
  nonisolated public func open() {
    connection.resume()
  }

  /// Leaves the relay, which ends the conversation.
  nonisolated public func close() {
    connection.cancel(with: .goingAway, reason: nil)
  }

  /// Waits for the helper and agrees a conversation's keys with it.
  ///
  /// Returns once the helper has shown that it holds the pairing secret, and not before, so a
  /// relay cannot stand in for it.
  public func establish() async throws {
    var handshake: LinkHandshake?
    var agreed: SecureLinkChannel?
    while conversation == nil {
      switch try await connection.receive() {
        case .string(RelayLinkSignal.joined.rawValue):
          let fresh = LinkHandshake(secret: secret, role: .phone)
          (handshake, agreed) = (fresh, nil)
          try await connection.send(.data(fresh.hello))
        case .data(let data):
          if var channel = agreed {
            guard try channel.open(data) == .pong else { throw LinkSecurityError.unreadableFrame }
            conversation = SecureLinkConversation(channel: channel, over: connection)
          } else {
            agreed = try handshake?.channel(answering: data)
          }
        default: continue
      }
    }
  }

  /// Sends the helper a message of the phone link.
  public func send(_ text: String) async throws {
    try await established().send(.message(text))
  }

  /// Waits for the helper's next message.
  ///
  /// - Throws: When the connection closes, the helper goes away, or a frame is not the helper's
  ///   next.
  public func receive() async throws -> String {
    let conversation = try established()
    while true {
      guard case .data(let sealed) = try await connection.receive() else {
        throw RelayLinkError.helperLeft
      }
      switch try await conversation.open(sealed) {
        case .message(let text): return text
        case .ping: try await conversation.send(.pong)
        case .pong:
          let answered = awaitingPong
          awaitingPong = []
          answered.forEach { $0() }
      }
    }
  }

  /// Asks the helper for a sign of life.
  ///
  /// - Parameter onAnswer: Called once the helper answers, and not at all if it never does. The
  ///   answer is noticed only while ``receive()`` is waiting.
  public func ping(onAnswer: @escaping @Sendable () -> Void) async {
    awaitingPong.append(onAnswer)
    try? await conversation?.send(.ping)
  }

  private func established() throws -> SecureLinkConversation {
    guard let conversation else { throw RelayLinkError.notEstablished }
    return conversation
  }
}

/// Why a link through a relay stopped or never started.
public enum RelayLinkError: Error {
  /// Nothing can be said before ``PhoneRelayLink/establish()`` returns.
  case notEstablished

  /// The helper is no longer at the other end.
  case helperLeft
}

extension URLSessionWebSocketTask {
  /// Pings the other end and waits to hear whether it answered.
  ///
  /// A connection that fails can report on one ping more than once; the first report counts.
  public func isAnsweringPing() async -> Bool {
    let (reports, report) = AsyncStream.makeStream(
      of: Bool.self,
      bufferingPolicy: .bufferingOldest(1)
    )
    sendPing { report.yield($0 == nil) }
    for await isAnswering in reports { return isAnswering }
    return false
  }
}
