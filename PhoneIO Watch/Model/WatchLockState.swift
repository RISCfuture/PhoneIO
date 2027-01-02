import Foundation
import Security

/// Tells whether the watch is unlocked, by whether the Keychain gives up an item it keeps only for
/// an unlocked watch.
enum WatchLockState {
  private static let marker: [CFString: Any] = [
    kSecClass: kSecClassGenericPassword,
    kSecAttrService: "codes.tim.PhoneIO.watchkitapp",
    kSecAttrAccount: "unlocked-marker"
  ]

  /// Whether the watch is unlocked; `false` whenever that can't be told.
  static var isUnlocked: Bool {
    switch SecItemCopyMatching(marker as CFDictionary, nil) {
      case errSecSuccess: true
      case errSecItemNotFound: placeMarker()
      default: false
    }
  }

  /// - Returns: Whether the marker was stored, which a locked watch refuses.
  private static func placeMarker() -> Bool {
    var item = marker
    item[kSecValueData] = Data([1])
    item[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
  }
}
