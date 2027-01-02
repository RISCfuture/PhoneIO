public import Foundation

/**
 Replaces an installed app with the one in a downloaded disk image, once the download’s signature
 shows that it comes from the same developer.

 The downloaded app is copied to a private folder and checked there, so what is installed is the
 very copy that was checked. The installed app isn’t touched until the check has passed.
 */
public struct UpdateInstaller: Sendable {
  /// Puts a checked app, the first argument, where the installed one is, the second.
  public typealias Replacement = @Sendable (_ update: URL, _ app: URL) async throws -> Void

  private let app: URL
  private let signature: UpdateSignature

  /// - Parameters:
  ///   - app: The installed app to replace.
  ///   - signature: The signature the update must carry.
  public init(app: URL, signature: UpdateSignature) {
    self.app = app
    self.signature = signature
  }

  /// Puts an app where the installed one is in a single step, so that one or the other is always
  /// in place.
  public static func swap(_ update: URL, for app: URL) throws {
    _ = try FileManager.default.replaceItemAt(
      app,
      withItemAt: update,
      options: .usingNewMetadataOnly
    )
  }

  /// Installs the app that a disk image holds.
  ///
  /// - Parameters:
  ///   - image: The disk image.
  ///   - replace: How to put the checked app in place.
  /// - Throws: ``UpdateError``, having left the installed app alone, when the download isn’t a
  ///   newer app with the required signature; otherwise whatever `replace` throws.
  @concurrent
  public func install(
    from image: URL,
    replace: Replacement = { try Self.swap($0, for: $1) }
  ) async throws {
    let staging = try makeStagingFolder()
    defer { try? FileManager.default.removeItem(at: staging) }

    let update = staging.appending(path: app.lastPathComponent, directoryHint: .isDirectory)
    try await DiskImage(file: image).withApp(mountedAt: staging.appending(path: "Image")) {
      try FileManager.default.copyItem(at: $0, to: update)
    }
    try signature.check(update)
    try checkIsCurrent(update)
    try await Quarantine.lift(from: update)
    try await replace(update, app)
  }

  /// Makes a folder on the installed app’s volume, where a swap is a rename.
  private func makeStagingFolder() throws -> URL {
    try FileManager.default.url(
      for: .itemReplacementDirectory,
      in: .userDomainMask,
      appropriateFor: app,
      create: true
    )
  }

  /// Refuses an earlier release, whose signature is as good as a new one’s but whose flaws may be
  /// known.
  private func checkIsCurrent(_ update: URL) throws {
    guard let installed = try buildNumber(of: app) else { return }
    guard let offered = try buildNumber(of: update), offered >= installed else {
      throw UpdateError.outdated
    }
  }

  private func buildNumber(of app: URL) throws -> UInt? {
    let file = app.appending(path: "Contents/Info.plist")
    return UInt(try PropertyListDecoder().decode(Info.self, from: Data(contentsOf: file)).build)
  }

  private struct Info: Decodable {
    let build: String

    enum CodingKeys: String, CodingKey {
      case build = "CFBundleVersion"
    }
  }
}
