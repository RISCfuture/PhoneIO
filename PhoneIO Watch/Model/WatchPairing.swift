import Foundation
import Observation
import PhoneIOCore
import Security
import WatchConnectivity

/// The pairing with the Mac, which the iPhone app hands over and takes back.
@Observable
final class WatchPairing: NSObject {
  private static let item: [CFString: Any] = [
    kSecClass: kSecClassGenericPassword,
    kSecAttrService: "codes.tim.PhoneIO.watchkitapp",
    kSecAttrAccount: "pairing"
  ]

  private static var stored: PairingInvitation? {
    get {
      var query = item
      query[kSecReturnData] = true
      var result: CFTypeRef?
      guard unsafe SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else {
        return nil
      }
      return (result as? Data).flatMap {
        try? JSONDecoder().decode(PairingInvitation.self, from: $0)
      }
    }
    set {
      SecItemDelete(item as CFDictionary)
      guard let newValue, let data = try? JSONEncoder().encode(newValue) else { return }
      var new = item
      new[kSecValueData] = data
      new[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
      SecItemAdd(new as CFDictionary, nil)
    }
  }

  /// Called when the iPhone app hands over a pairing or takes it back.
  @ObservationIgnored var onChange: () -> Void = {}

  private(set) var invitation: PairingInvitation?

  /// - Parameter invitation: A pairing to start with, for previews; `nil` reads the stored one.
  init(invitation: PairingInvitation? = nil) {
    self.invitation = invitation ?? Self.stored
    super.init()
  }

  func start() {
    WCSession.default.delegate = self
    WCSession.default.activate()
  }

  /// Takes what the iPhone app shares now: its pairing, or none once it has unpaired.
  private func adopt(_ shared: PairingInvitation?) {
    guard shared != invitation else { return }
    Self.stored = shared
    invitation = shared
    onChange()
  }
}

extension WatchPairing: WCSessionDelegate {
  nonisolated func session(
    _ session: WCSession,
    activationDidCompleteWith _: WCSessionActivationState,
    error _: (any Error)?
  ) {
    let context = session.receivedApplicationContext
    guard !context.isEmpty else { return }
    let shared = PairingInvitation(watchContext: context)
    Task { @MainActor in adopt(shared) }
  }

  nonisolated func session(
    _: WCSession,
    didReceiveApplicationContext applicationContext: [String: Any]
  ) {
    let shared = PairingInvitation(watchContext: applicationContext)
    Task { @MainActor in adopt(shared) }
  }
}
