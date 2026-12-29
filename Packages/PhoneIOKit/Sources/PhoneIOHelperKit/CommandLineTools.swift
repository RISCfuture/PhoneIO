import Foundation

/// Finds command-line tools the helper runs.
enum CommandLineTools {
  private static let fallbackDirectories = ["/opt/homebrew/bin", "/usr/local/bin"]

  /// The first executable of that name on `PATH` or in the folders Homebrew and installers use.
  static func find(_ name: String) -> URL? {
    let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
    let directories = path.split(separator: ":").map(String.init) + fallbackDirectories
    return
      directories
      .map { URL(filePath: $0).appending(path: name) }
      .first { FileManager.default.isExecutableFile(atPath: $0.path) }
  }
}
