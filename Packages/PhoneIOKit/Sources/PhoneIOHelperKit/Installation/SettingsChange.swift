public import Foundation

/// A rewrite of one of the person's configuration files, shown to them before it is made.
public struct SettingsChange: Sendable, Equatable {
  /// The file as the person names it, which may be a link.
  public let file: URL

  /// A unified diff from the file as it stands to `contents`.
  public let diff: String

  /// What the file held when the change was worked out; `nil` when it did not exist.
  let original: String?

  let contents: String

  /// Makes sure the file still holds what the diff was made from.
  ///
  /// - Throws: ``InstallationError/changedSinceReview(_:)`` when it does not.
  func checkIsCurrent() throws {
    guard try file.settingsContents() == original else {
      throw InstallationError.changedSinceReview(file)
    }
  }

  /// Writes the new contents through any link, so a linked file stays linked.
  func write() throws {
    try checkIsCurrent()
    let destination = file.resolvingSymlinksInPath()
    try FileManager.default.createDirectory(
      at: destination.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    try contents.write(to: destination, atomically: true, encoding: .utf8)
  }
}
