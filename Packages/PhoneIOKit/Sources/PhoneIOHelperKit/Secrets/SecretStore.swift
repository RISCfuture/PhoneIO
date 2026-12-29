public import Foundation

/// A secret the helper keeps for itself.
public enum Secret: String, Sendable, CaseIterable, Codable {
  /// The OpenAI API key that pays for calls.
  case openAIKey = "openai-key"

  /// The APNs signing key, in PEM form.
  case pushKey = "push-key"

  /// The shared secret the paired phone presents.
  case pairingToken = "pairing-token"
}

/// Keeps the helper's secrets.
public protocol SecretStore: Sendable {
  /// - Returns: The secret, or `nil` when none is stored.
  func read(_ secret: Secret) throws -> String?

  func write(_ value: String, for secret: Secret) throws

  func remove(_ secret: Secret) throws
}

/// A failure to use the Keychain.
enum SecretStoreError: LocalizedError, Equatable {
  case keychain(status: Int32)

  var errorDescription: String? {
    String(localized: "Couldn’t use the Keychain.", bundle: .module)
  }

  var failureReason: String? {
    switch self {
      case .keychain(let status):
        String(
          localized:
            "The Keychain answered with status \(status, format: .number.grouping(.never)).",
          bundle: .module
        )
    }
  }
}
