import Foundation
import Testing

@testable import PhoneIOHelperKit

struct `Putting phoneio on the PATH` {
  private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

  private var folder: URL { root.appending(path: "bin", directoryHint: .isDirectory) }

  init() throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  private func makeTool(in parent: String) throws -> CommandLineToolLink {
    let resources = root.appending(path: "\(parent)/PhoneIO Helper.app/Contents/Resources")
    try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
    let tool = resources.appending(path: "phoneio")
    try Data().write(to: tool)
    return CommandLineToolLink(tool: tool, downloads: root.appending(path: "Downloads"))
  }

  @Test
  func `replaces the link an earlier copy of the app left`() throws {
    let old = try makeTool(in: "Old"), new = try makeTool(in: "New")
    let link = try old.install(in: folder)
    #expect(new.installed(in: folder) != link)

    try new.install(in: folder)

    #expect(new.installed(in: folder) == link)
    #expect(old.installed(in: folder) != link)
  }

  @Test
  func `leaves another command’s link alone until the person agrees to replace it`() throws {
    let tool = try makeTool(in: "New")
    let link = folder.appending(path: "phoneio", directoryHint: .notDirectory)
    try FileManager.default.createSymbolicLink(
      atPath: link.path,
      withDestinationPath: "/usr/bin/true"
    )

    #expect(throws: CommandLineToolError.linkedElsewhere(link, destination: "/usr/bin/true")) {
      try tool.install(in: folder)
    }
    let destination = try FileManager.default.destinationOfSymbolicLink(atPath: link.path)
    #expect(destination == "/usr/bin/true")

    try tool.install(in: folder, replacesOthers: true)
    #expect(tool.installed(in: folder) == link)
  }

  @Test
  func `keeps the old link when the new one can’t be made`() throws {
    let old = try makeTool(in: "Old"), new = try makeTool(in: "New")
    let link = try old.install(in: folder)
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)

    #expect(throws: CommandLineToolError.self) { try new.install(in: folder) }

    #expect(old.installed(in: folder) == link)
  }

  @Test
  func `refuses to link to an app in the Downloads folder`() throws {
    let tool = try makeTool(in: "Downloads")

    #expect(throws: CommandLineToolError.appIsTemporary) { try tool.install(in: folder) }
  }

  @Test
  func `leaves a file that is not a link alone`() throws {
    let tool = try makeTool(in: "New")
    let file = folder.appending(path: "phoneio", directoryHint: .notDirectory)
    try Data("mine".utf8).write(to: file)

    #expect(throws: CommandLineToolError.occupied(file)) { try tool.install(in: folder) }
    #expect(try String(contentsOf: file, encoding: .utf8) == "mine")
  }

  @Test
  func `offers a command for Terminal when the folder is closed to the person`() throws {
    let tool = try makeTool(in: "Tim’s 'New'")
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)

    let command = tool.administratorCommand(for: folder)

    #expect(throws: CommandLineToolError.needsAdministrator(command: command)) {
      try tool.install(in: folder)
    }
    #expect(command.contains(#"Tim’s '\''New'\''"#))
  }
}
