import Foundation
import Security

/// Keeps the helper's secrets in the login Keychain as generic passwords.
struct KeychainSecretStore: SecretStore {
  private let service: String

  init(service: String = "codes.tim.PhoneIO.Helper") {
    self.service = service
  }

  func read(_ secret: Secret) throws -> String? {
    var query = item(for: secret)
    query[kSecReturnData] = true
    query[kSecMatchLimit] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = unsafe SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound { return nil }
    try check(status)
    return (result as? Data).flatMap { String(bytes: $0, encoding: .utf8) }
  }

  func write(_ value: String, for secret: Secret) throws {
    let data = Data(value.utf8)
    let status = SecItemUpdate(
      item(for: secret) as CFDictionary,
      [kSecValueData: data] as CFDictionary
    )
    guard status == errSecItemNotFound else {
      try check(status)
      return
    }
    var new = item(for: secret)
    new[kSecValueData] = data
    try check(SecItemAdd(new as CFDictionary, nil))
  }

  func remove(_ secret: Secret) throws {
    let status = SecItemDelete(item(for: secret) as CFDictionary)
    if status != errSecItemNotFound { try check(status) }
  }

  private func item(for secret: Secret) -> [CFString: Any] {
    [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: service,
      kSecAttrAccount: secret.rawValue
    ]
  }

  private func check(_ status: OSStatus) throws {
    guard status == errSecSuccess else { throw SecretStoreError.keychain(status: status) }
  }
}
