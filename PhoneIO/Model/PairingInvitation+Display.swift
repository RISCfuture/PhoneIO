import Foundation
import PhoneIOCore

extension PairingInvitation {
  /// The Mac's address on the network, when the phone reaches it without the relay.
  var address: String? { endpoint.map { $0.host() ?? $0.absoluteString } }

  /// Whether the pairing is a simulator's with the Mac it runs on, which it reaches at the loopback
  /// address.
  var isWithSimulatorsOwnMac: Bool { endpoint?.host() == "127.0.0.1" }

  /// The Mac's name, or its address when it gave none.
  var displayName: String { macName.isEmpty ? address ?? String(localized: "Your Mac") : macName }
}
