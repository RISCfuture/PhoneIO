import PhoneIOCore

/// The watch's connection to the helper, open while the app is in use or a call is on.
final class WatchLink {
  var onMessage: (HelperMessage) -> Void = { _ in }

  /// Called when the connection drops, or can't be made.
  var onDrop: () -> Void = {}

  /// What the watch says of itself on connecting.
  var registration: () -> PhoneRegistration = { PhoneRegistration(name: "", pushToken: nil) }

  /// Whether the watch is unlocked, which the helper is told on connecting.
  var isUnlocked: () -> Bool = { false }

  var isOpen: Bool { link != nil }

  /// Whether the helper is hearing what the watch sends.
  private(set) var isEstablished = false

  private var link: PhoneRelayLink?
  private var conversation: Task<Void, Never>?
  private var queued: [PhoneMessage] = []

  func open(to invitation: PairingInvitation) {
    guard link == nil else { return }
    let link = PhoneRelayLink(
      relay: invitation.linkRelay,
      secret: LinkSecret(token: invitation.token, handset: .watch)
    )
    self.link = link
    conversation = Task { await converse(over: link) }
  }

  /// Sends a message now, or once the helper is reached if the link is still opening. A closed
  /// link sends nothing.
  func send(_ message: PhoneMessage) async {
    guard let link else { return }
    guard isEstablished else {
      queued.append(message)
      return
    }
    try? await link.send(PhoneLinkCoding.encode(message))
  }

  func close() {
    conversation?.cancel()
    link?.close()
    (link, conversation, isEstablished, queued) = (nil, nil, false, [])
  }

  private func converse(over link: PhoneRelayLink) async {
    link.open()
    do {
      try await link.establish()
      queued.insert(contentsOf: [.registered(registration()), .unlocked(isUnlocked())], at: 0)
      while !queued.isEmpty {
        try await link.send(PhoneLinkCoding.encode(queued.removeFirst()))
      }
      isEstablished = true
      while !Task.isCancelled {
        let text = try await link.receive()
        (try? PhoneLinkCoding.decode(HelperMessage.self, from: text)).map(onMessage)
      }
    } catch {
      guard !Task.isCancelled, self.link === link else { return }
      close()
      onDrop()
    }
  }
}
