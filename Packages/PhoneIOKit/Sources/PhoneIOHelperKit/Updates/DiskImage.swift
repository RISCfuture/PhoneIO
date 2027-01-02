import Foundation

/// A disk image, and the app it carries.
struct DiskImage {
  private static let tool = URL(filePath: "/usr/bin/hdiutil")

  let file: URL

  /// Attaches the image, hidden from the Finder, for as long as `body` runs.
  ///
  /// - Parameters:
  ///   - mountPoint: The folder to attach it at, which is created.
  ///   - body: What to do with the app the image holds.
  /// - Throws: ``UpdateError/unreadableImage(_:)`` or ``UpdateError/appMissing``, or whatever
  ///   `body` throws.
  func withApp(mountedAt mountPoint: URL, _ body: (URL) throws -> Void) async throws {
    try await attach(at: mountPoint)
    let result = Result { try body(app(in: mountPoint)) }
    await detach(from: mountPoint)
    try result.get()
  }

  private func attach(at mountPoint: URL) async throws {
    try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
    let output = try await ChildProcess.run(
      Self.tool,
      arguments: [
        "attach", file.path, "-mountpoint", mountPoint.path, "-readonly", "-nobrowse",
        "-noautoopen"
      ]
    )
    guard output.status == 0 else {
      // Warnings come first, and the reason last.
      throw UpdateError.unreadableImage(
        output.text.split(separator: "\n").last.map(String.init) ?? ""
      )
    }
  }

  /// Leaves the image attached when it can’t be detached, which costs nothing but the mount.
  private func detach(from mountPoint: URL) async {
    _ = try? await ChildProcess.run(Self.tool, arguments: ["detach", mountPoint.path, "-force"])
  }

  /// The one app at the top of the image, ignoring links such as the one to Applications.
  private func app(in folder: URL) throws -> URL {
    let apps = try FileManager.default
      .contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey])
      .filter { item in
        try item.pathExtension == "app"
          && item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
      }
    guard let app = apps.first, apps.count == 1 else { throw UpdateError.appMissing }
    return app
  }
}
