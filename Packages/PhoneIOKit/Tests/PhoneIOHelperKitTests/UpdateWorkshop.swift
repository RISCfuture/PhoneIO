import Foundation
import Testing

@testable import PhoneIOHelperKit

/// Builds small apps, and the disk images that carry them, in a throwaway folder.
struct UpdateWorkshop {
  let identifier: String

  private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

  init(identifier: String) {
    self.identifier = identifier
  }

  /// Makes an app with a resource and a nested tool.
  func makeApp(build: Int, in folder: String, signing: Signing = .adHoc) async throws -> URL {
    let app = root.appending(path: "\(folder)/PhoneIO Helper.app", directoryHint: .isDirectory)
    let main = app.appending(path: "Contents/MacOS/PhoneIO Helper")
    let tool = app.appending(path: "Contents/Helpers/tool")
    try writeExecutable(to: main)
    try writeExecutable(to: tool)
    try write(Data("Notes".utf8), to: app.appending(path: "Contents/Resources/Notes.txt"))
    try write(try info(build: build), to: app.appending(path: "Contents/Info.plist"))
    switch signing {
      case .adHoc:
        for code in [tool, app] { try await run("codesign", "--force", "--sign", "-", code.path) }
      case .none: try await run("codesign", "--remove-signature", main.path)
    }
    return app
  }

  func makeImage(holding apps: [URL]) async throws -> URL {
    let image = root.appending(path: "Update.dmg")
    let contents = root.appending(path: "Contents of image")
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    for app in apps {
      try FileManager.default.copyItem(at: app, to: contents.appending(path: app.lastPathComponent))
    }
    try await run("hdiutil", "create", "-srcfolder", contents.path, "-quiet", image.path)
    return image
  }

  func build(of app: URL) throws -> String? {
    let data = try Data(contentsOf: app.appending(path: "Contents/Info.plist"))
    let info = try PropertyListDecoder().decode([String: String].self, from: data)
    return info["CFBundleVersion"]
  }

  private func info(build: Int) throws -> Data {
    try PropertyListEncoder().encode([
      "CFBundleExecutable": "PhoneIO Helper",
      "CFBundleIdentifier": identifier,
      "CFBundlePackageType": "APPL",
      "CFBundleVersion": String(build)
    ])
  }

  /// Copies a system command, which is a ready-made executable.
  private func writeExecutable(to file: URL) throws {
    try write(try Data(contentsOf: URL(filePath: "/usr/bin/true")), to: file)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
  }

  private func write(_ data: Data, to file: URL) throws {
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    try data.write(to: file)
  }

  private func run(_ tool: String, _ arguments: String...) async throws {
    let output = try await ChildProcess.run(
      URL(filePath: "/usr/bin/\(tool)"),
      arguments: arguments
    )
    try #require(output.status == 0, "\(tool): \(output.text)")
  }

  enum Signing {
    case none, adHoc
  }
}
