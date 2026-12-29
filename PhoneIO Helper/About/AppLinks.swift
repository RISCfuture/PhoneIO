import Foundation

/// The web addresses the app links to.
nonisolated enum AppLinks {
  static let website = URL(string: "https://riscfuture.github.io/PhoneIO/")!
  static let privacyPolicy = URL(string: "https://riscfuture.github.io/PhoneIO/privacy.html")!
  static let sourceCode = URL(string: "https://github.com/RISCfuture/PhoneIO")!

  /// Where the person makes the API key that pays for calls.
  static let openAIKeys = URL(string: "https://platform.openai.com/api-keys")!

  /// Where the person makes the key that rings the phone.
  static let pushKeys = URL(string: "https://developer.apple.com/account/resources/authkeys/list")!
}
