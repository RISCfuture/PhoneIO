import PhoneIOCore

/// The watch's connection to the helper, open while the app is in use or a call is on.
final class WatchLink {
  /// How often the watch looks at whether it has been locked or unlocked.
  private static let lockCheckInterval: Duration = .seconds(3)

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

  /// Tells the helper each time the watch is locked or unlocked, for as long as the link is open.
  private func reportLockChanges(since wasUnlocked: Bool, over link: PhoneRelayLink) async {
    var wasUnlocked = wasUnlocked
    while (try? await Task.sleep(for: Self.lockCheckInterval)) != nil, self.link === link {
      let isUnlocked = isUnlocked()
      guard isUnlocked != wasUnlocked else { continue }
      wasUnlocked = isUnlocked
      await send(.unlocked(isUnlocked))
    }
  }

  private func converse(over link: PhoneRelayLink) async {
    link.open()
    do {
      try await link.establish()
      let wasUnlocked = isUnlocked()
      queued.insert(contentsOf: [.registered(registration()), .unlocked(wasUnlocked)], at: 0)
      while !queued.isEmpty {
        try await link.send(PhoneLinkCoding.encode(queued.removeFirst()))
      }
      isEstablished = true
      let watching = Task { await reportLockChanges(since: wasUnlocked, over: link) }
      defer { watching.cancel() }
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
