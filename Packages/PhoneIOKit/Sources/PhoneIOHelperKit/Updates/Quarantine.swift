import CoreServices
public import Foundation

/// The mark on a downloaded file that has Gatekeeper check what is in it before it may be opened.
public enum Quarantine {
  private static let tool = URL(filePath: "/usr/bin/xattr")
  private static let attribute = "com.apple.quarantine"

  /// Marks a file the app downloaded.
  public static func mark(_ file: URL) throws {
    var file = file, values = URLResourceValues()
    values.quarantineProperties = [
      kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload as String
    ]
    try file.setResourceValues(values)
  }

  /// Takes the mark off an app and everything in it.
  static func lift(from app: URL) async throws {
    _ = try await ChildProcess.run(tool, arguments: ["-rd", attribute, app.path])
  }
}
