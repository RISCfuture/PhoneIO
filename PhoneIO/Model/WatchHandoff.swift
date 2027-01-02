import PhoneIOCore
import WatchConnectivity

/// Shares the pairing with the PhoneIO app on a paired Apple Watch, and takes it back on unpairing.
final class WatchHandoff: NSObject {
  /// What marks the shared context as changed when there is no pairing left to share.
  private static let unpaired: [String: Any] = ["unpaired": true]

  private var invitation: PairingInvitation?

  func share(_ invitation: PairingInvitation?) {
    self.invitation = invitation
    guard WCSession.isSupported() else { return }
    if WCSession.default.activationState == .activated {
      update()
    } else {
      WCSession.default.delegate = self
      WCSession.default.activate()
    }
  }

  private func update() {
    try? WCSession.default.updateApplicationContext(invitation?.watchContext ?? Self.unpaired)
  }
}

extension WatchHandoff: WCSessionDelegate {
  nonisolated func session(
    _: WCSession,
    activationDidCompleteWith state: WCSessionActivationState,
    error _: (any Error)?
  ) {
    guard state == .activated else { return }
    Task { @MainActor in update() }
  }

  nonisolated func sessionDidBecomeInactive(_: WCSession) {}

  nonisolated func sessionDidDeactivate(_ session: WCSession) {
    session.activate()
  }
}
