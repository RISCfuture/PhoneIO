import Foundation
import PhoneIOCore
import Security

/// Issues the invitation a phone pairs with.
struct Pairing: Sendable {
  private static let tokenLength = 32

  let secrets: any SecretStore

  /// An invitation carrying the pairing token, which is created on first use.
  ///
  /// - Parameters:
  ///   - endpoint: Where the phone reaches the link directly, if anywhere.
  ///   - relay: The relay that carries the link otherwise, when it is not the standard one.
  func invitation(endpoint: URL?, relay: URL?) throws -> PairingInvitation {
    PairingInvitation(
      endpoint: endpoint,
      token: try existingToken() ?? newToken(),
      macName: MacName.current,
      relay: relay
    )
  }

  /// Withdraws the pairing token, so the phone that holds it can no longer connect.
  func revoke() throws {
    try secrets.remove(.pairingToken)
  }

  private func existingToken() throws -> String? {
    try secrets.read(.pairingToken)
  }

  private func newToken() throws -> String {
    var bytes = [UInt8](repeating: 0, count: Self.tokenLength)
    let status = unsafe SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
    guard status == errSecSuccess else { throw SecretStoreError.keychain(status: status) }
    let token = Data(bytes).base64EncodedString()
      .replacing("+", with: "-")
      .replacing("/", with: "_")
      .replacing("=", with: "")
    try secrets.write(token, for: .pairingToken)
    return token
  }
}
