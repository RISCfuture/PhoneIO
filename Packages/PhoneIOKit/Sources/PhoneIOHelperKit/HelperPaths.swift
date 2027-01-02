public import Foundation

/// Where the helper keeps its socket and the files it installs.
public struct HelperPaths: Sendable {
  /// The paths every installed component agrees on: `~/.phoneio`.
  public static let standard = Self(
    directory: FileManager.default.homeDirectoryForCurrentUser.appending(path: ".phoneio")
  )

  private static let ownerOnly = 0o700

  public let directory: URL

  /// The Unix socket the mod, the Codex hooks and the CLI reach the helper on.
  public var socket: URL { directory.appending(path: "helper.sock") }

  /// The folder Claude Code loads the mod from.
  public var installedMod: URL { directory.appending(path: "mods/phoneio") }

  /// The helper's settings that are not secret.
  public var settings: URL { directory.appending(path: "settings.json") }

  /// What each day's calls used of the paid services.
  public var spending: URL { directory.appending(path: "spending.json") }

  /// The instructions worded during calls that can still be sent.
  public var drafts: URL { directory.appending(path: "drafts.json") }

  /// The instructions no session is yet known to have taken.
  public var outbox: URL { directory.appending(path: "outbox.json") }

  public init(directory: URL) {
    self.directory = directory
  }

  /// Creates the directory if need be, and makes it readable by its owner alone.
  public func prepareDirectory() throws {
    try FileManager.default.createDirectory(
      at: directory,
      withIntermediateDirectories: true,
      attributes: [.posixPermissions: Self.ownerOnly]
    )
    try FileManager.default.setAttributes(
      [.posixPermissions: Self.ownerOnly],
      ofItemAtPath: directory.resolvingSymlinksInPath().path
    )
  }
}
