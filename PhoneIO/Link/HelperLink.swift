import Foundation
import OSLog
import Observation
import PhoneIOCore

/// The phone's connection to the helper on the Mac, kept open while the app needs it.
@Observable
final class HelperLink {
  /// How long an attempt to reach the helper may take.
  static let attemptLimit: Duration = .seconds(10)

  private static let log = Logger(subsystem: "codes.tim.PhoneIO", category: "link")
  private static let retryDelay: Duration = .seconds(2)
  private static let pulseInterval: Duration = .seconds(15)
  private static let queueLimit = 32

  private(set) var state: State = .disconnected

  /// How the helper is reached; `nil` unless it is connected.
  private(set) var route: LinkRoute?

  /// Whether the last finished attempt to reach the helper failed, which holds while the link tries
  /// again.
  private(set) var isUnreachable = false

  /// When the helper last gave a sign of life.
  @ObservationIgnored private(set) var lastHeardAt = Date.distantPast

  /// Called with each message from the helper.
  @ObservationIgnored var onMessage: (HelperMessage) -> Void = { _ in }

  /// Called when the connection to the helper drops.
  @ObservationIgnored var onDrop: () -> Void = {}

  /// Called before each attempt to connect, ahead of the registration that opens it.
  @ObservationIgnored var onConnecting: () -> Void = {}

  /// What identifies this phone; sent first on every connection.
  @ObservationIgnored var registration: PhoneRegistration? {
    didSet { if registration != oldValue, state == .connected { register() } }
  }

  /// Whether the phone is unlocked; sent on every connection and whenever it changes.
  @ObservationIgnored var isUnlocked = false {
    didSet { if isUnlocked != oldValue, state == .connected { send(.unlocked(isUnlocked)) } }
  }

  @ObservationIgnored private let openSocket: (PairingInvitation) -> any LinkSocket
  @ObservationIgnored private var invitation: PairingInvitation?
  @ObservationIgnored private var socket: (any LinkSocket)?
  @ObservationIgnored private var connecting: Task<Void, Never>?
  @ObservationIgnored private var queued: [PhoneMessage] = []

  private var currentRegistration: PhoneRegistration {
    registration ?? PhoneRegistration(name: "", pushToken: nil)
  }

  init(openSocket: @escaping (PairingInvitation) -> any LinkSocket) {
    self.openSocket = openSocket
  }

  /// Connects to the helper and reconnects whenever the connection drops.
  func start(with invitation: PairingInvitation) {
    guard connecting == nil else { return }
    self.invitation = invitation
    state = .connecting
    connecting = Task {
      while !Task.isCancelled, let invitation = self.invitation {
        let wasConnected = await converse(with: invitation)
        guard !Task.isCancelled else { return }
        (state, isUnreachable, route) = (
          wasConnected ? .connecting : .disconnected, !wasConnected, nil
        )
        if wasConnected { onDrop() }
        try? await Task.sleep(for: Self.retryDelay)
      }
    }
  }

  /// Disconnects from the helper for good.
  ///
  /// - Parameter farewell: A last message for the helper, sent only if it is connected.
  func stop(saying farewell: PhoneMessage? = nil) {
    let (socket, wasConnected) = (socket, state == .connected)
    disconnect()
    invitation = nil
    queued = []
    (state, isUnreachable, route) = (.disconnected, false, nil)
    Task {
      if wasConnected, let farewell {
        try? await socket?.send(PhoneLinkCoding.encode(farewell))
      }
      socket?.close()
    }
  }

  /// Takes up a change to the pairing, such as a new address for the Mac, from the next attempt
  /// to connect.
  func adopt(_ invitation: PairingInvitation) {
    guard self.invitation != nil else { return }
    self.invitation = invitation
  }

  /// Asks a connected helper for its sessions again, or tries at once to reach one that is not.
  func refresh() {
    if state == .connected {
      register()
    } else if let invitation {
      let abandoned = socket
      disconnect()
      abandoned?.close()
      start(with: invitation)
    }
  }

  /// Sends a message now, or as soon as the helper is reachable.
  func send(_ message: PhoneMessage) {
    guard state == .connected, let socket else {
      queued = Array((queued + [message]).suffix(Self.queueLimit))
      return
    }
    Task { try? await socket.send(PhoneLinkCoding.encode(message)) }
  }

  /// Sends a message only if the helper is reachable now, for one that must not go out later on its
  /// own.
  ///
  /// - Returns: Whether the message went out.
  func sendNow(_ message: PhoneMessage) async -> Bool {
    guard state == .connected, let socket else { return false }
    return (try? await socket.send(PhoneLinkCoding.encode(message))) != nil
  }

  private func disconnect() {
    connecting?.cancel()
    connecting = nil
    socket = nil
  }

  /// Talks with the helper until the connection drops.
  ///
  /// - Returns: Whether the helper was reached at all.
  private func converse(with invitation: PairingInvitation) async -> Bool {
    let socket = openSocket(invitation)
    self.socket = socket
    defer { socket.close() }
    let limit = Task { await close(socket, after: Self.attemptLimit) }
    defer { limit.cancel() }
    onConnecting()
    socket.open()
    do {
      try await socket.establish()
      try await socket.send(PhoneLinkCoding.encode(PhoneMessage.registered(currentRegistration)))
      try await socket.send(PhoneLinkCoding.encode(PhoneMessage.unlocked(isUnlocked)))
      try Task.checkCancellation()
    } catch {
      return false
    }
    limit.cancel()
    (state, isUnreachable, lastHeardAt, route) = (.connected, false, .now, socket.route)
    let pulse = Task { await checkPulse(through: socket) }
    defer { pulse.cancel() }
    flushQueue()
    while let text = try? await socket.receive(), !Task.isCancelled {
      receive(text)
    }
    return true
  }

  private func close(_ socket: any LinkSocket, after limit: Duration) async {
    if (try? await Task.sleep(for: limit)) != nil { socket.close() }
  }

  /// Closes the connection once the helper stops answering, which a sleeping Mac does without
  /// closing it.
  private func checkPulse(through socket: any LinkSocket) async {
    while !Task.isCancelled {
      let asked = Date.now
      socket.ping { [weak self] in self?.lastHeardAt = .now }
      guard (try? await Task.sleep(for: Self.pulseInterval)) != nil else { return }
      if lastHeardAt < asked { socket.close() }
    }
  }

  /// Hands on a message, skipping one that this version of the app can’t read.
  private func receive(_ text: String) {
    lastHeardAt = .now
    guard let message = try? PhoneLinkCoding.decode(HelperMessage.self, from: text) else {
      Self.log.notice("Skipped a message from the helper that this version can’t read.")
      return
    }
    onMessage(message)
  }

  private func register() {
    send(.registered(currentRegistration))
  }

  private func flushQueue() {
    let messages = queued
    queued = []
    messages.forEach(send)
  }

  enum State {
    /// The last attempt to reach the helper failed; the link keeps trying.
    case disconnected

    /// Trying for the first time, or again after a connection dropped.
    case connecting

    case connected
  }
}
