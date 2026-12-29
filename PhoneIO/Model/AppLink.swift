import Foundation

/// The app’s pages on the web.
enum AppLink {
  static let privacyPolicy = page("https://riscfuture.github.io/PhoneIO/privacy.html")
  static let helperDownload = page("https://riscfuture.github.io/PhoneIO/#download")
  static let support = page("https://riscfuture.github.io/PhoneIO/support.html")
  static let source = page("https://github.com/RISCfuture/PhoneIO")
  static let webRTC = page("https://github.com/stasel/WebRTC")
  static let sentry = page("https://github.com/getsentry/sentry-cocoa")

  private static func page(_ address: StaticString) -> URL {
    guard let url = URL(string: "\(address)") else {
      preconditionFailure("\(address) is not a URL")
    }
    return url
  }
}
