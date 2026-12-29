import Foundation
import Testing

@testable import PhoneIOHelperKit

struct `Weighing a folder to share` {
  private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

  private var home: String { root.appending(path: "Users/me").path }

  init() throws {
    try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
  }

  @Test(arguments: [
    ("Code/Atlas", FolderToShare.Breadth.project),
    ("Code", .project),
    ("Documents/Atlas", .project),
    ("Documents", .broad),
    (".ssh", .broad),
    ("Library/Mail", .broad),
    ("Code/..", .refused),
    ("..", .refused)
  ])
  func `tells a project from a folder that holds much more`(
    folder: String,
    breadth: FolderToShare.Breadth
  ) {
    #expect(FolderToShare("\(home)/\(folder)", home: home).breadth == breadth)
  }

  @Test
  func `sees through a link and a path in the wrong case`() throws {
    let link = root.appending(path: "innocent")
    try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: home)

    #expect(FolderToShare(link.path, home: home).breadth == .refused)
    #expect(FolderToShare(home.uppercased(), home: home).breadth == .refused)
  }

  @Test(arguments: [("/", FolderToShare.Breadth.refused), ("/Applications", .broad)])
  func `knows a disk and the folders at its root`(folder: String, breadth: FolderToShare.Breadth) {
    #expect(FolderToShare(folder, home: home).breadth == breadth)
  }
}
