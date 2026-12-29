import Foundation
import PhoneIOCore

/// Reads which push service issues this build’s tokens from its provisioning profile.
///
/// App Store builds carry no profile, and TestFlight builds are provisioned for production, so
/// only a profile that names the development service selects it.
enum ProvisioningProfile {
  static let pushEnvironment: PushEnvironment = isForDevelopment ? .development : .production

  /// The profile is a signed envelope around a property list, so it is searched as text.
  private static var isForDevelopment: Bool {
    guard
      let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
      let profile = try? String(contentsOf: url, encoding: .isoLatin1)
    else { return false }
    return profile.contains(/<key>aps-environment<\/key>\s*<string>development<\/string>/)
  }
}
