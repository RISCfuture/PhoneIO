import Foundation
import Security

/**
 The code signature an update must carry before it may be installed: a Developer ID signature from
 the team, and with the identifier, of the app it replaces.
 */
public struct UpdateSignature: Sendable {
  /// Checks every architecture and all nested code, and refuses anything the signature leaves
  /// open: unsealed files, symbolic links out of the bundle and resource forks.
  private static let flags = SecCSFlags(
    rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate
      | kSecCSRestrictSymlinks | kSecCSRestrictToAppLike | kSecCSRestrictSidebandData
  )

  /// The requirement, in the code signing requirement language.
  private let requirement: String

  /// - Parameter requirement: What the signature must satisfy, in the code signing requirement
  ///   language.
  init(requirement: String) {
    self.requirement = requirement
  }

  /// - Parameters:
  ///   - identifier: The signing identifier the app must carry.
  ///   - team: The identifier of the team whose Developer ID certificate must have signed it.
  /// - Throws: ``UpdateError/unidentifiedApp`` when either holds characters that no identifier has
  ///   and that could change what the requirement means.
  init(identifier: String, team: String) throws {
    guard identifier.wholeMatch(of: /[A-Za-z0-9.-]+/) != nil,
      team.wholeMatch(of: /[A-Z0-9]+/) != nil
    else { throw UpdateError.unidentifiedApp }

    // The two fields mark Apple’s Developer ID authority and a Developer ID Application
    // certificate, which tell it from one for development or for the App Store.
    self.init(
      requirement: """
        anchor apple generic and identifier "\(identifier)" and certificate \
        1[field.1.2.840.113635.100.6.2.6] exists and certificate \
        leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = "\(team)"
        """
    )
  }

  /// The signature an update to the running app must carry.
  ///
  /// - Throws: ``UpdateError/unidentifiedApp`` when the running app is unsigned or signed ad hoc,
  ///   and so names no team to hold an update to.
  public static func matchingRunningApp() throws -> Self {
    guard let signer = runningAppSigner() else { throw UpdateError.unidentifiedApp }
    return try Self(identifier: signer.identifier, team: signer.team)
  }

  private static func runningAppSigner() -> (identifier: String, team: String)? {
    var running: SecCode?, onDisk: SecStaticCode?, information: CFDictionary?
    guard unsafe SecCodeCopySelf([], &running) == errSecSuccess, let running,
      unsafe SecCodeCopyStaticCode(running, [], &onDisk) == errSecSuccess, let onDisk,
      unsafe SecCodeCopySigningInformation(
        onDisk,
        SecCSFlags(rawValue: kSecCSSigningInformation),
        &information
      ) == errSecSuccess,
      let information = information as? [String: Any],
      let identifier = information[kSecCodeInfoIdentifier as String] as? String,
      let team = information[kSecCodeInfoTeamIdentifier as String] as? String
    else { return nil }
    return (identifier, team)
  }

  private static func verify(_ status: OSStatus) throws {
    guard status == errSecSuccess else { throw UpdateError.unverified(status) }
  }

  /// Checks that the app’s signature is the one required and that it covers the app as it stands.
  ///
  /// - Throws: ``UpdateError/unverified(_:)`` when it is not, or does not.
  func check(_ app: URL) throws {
    var code: SecStaticCode?
    try Self.verify(unsafe SecStaticCodeCreateWithPath(app as CFURL, [], &code))
    var compiled: SecRequirement?
    try Self.verify(unsafe SecRequirementCreateWithString(requirement as CFString, [], &compiled))
    guard let code, let compiled else { throw UpdateError.unverified(errSecInternalError) }
    try Self.verify(SecStaticCodeCheckValidity(code, Self.flags, compiled))
  }
}
