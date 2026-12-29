import Foundation
import PhoneIOCore
import Security

/// Remembers which Mac the phone is paired with.
protocol PairingStore: AnyObject {
  var invitation: PairingInvitation? { get set }
}

/// Keeps the pairing with the Mac in the Keychain, readable while the phone is locked.
final class KeychainPairingStore: PairingStore {
  private static let item: [CFString: Any] = [
    kSecClass: kSecClassGenericPassword,
    kSecAttrService: "codes.tim.PhoneIO",
    kSecAttrAccount: "pairing"
  ]

  var invitation: PairingInvitation? {
    get {
      var query = Self.item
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
      SecItemDelete(Self.item as CFDictionary)
      guard let newValue, let data = try? JSONEncoder().encode(newValue) else { return }
      var new = Self.item
      new[kSecValueData] = data
      new[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
      SecItemAdd(new as CFDictionary, nil)
    }
  }
}
