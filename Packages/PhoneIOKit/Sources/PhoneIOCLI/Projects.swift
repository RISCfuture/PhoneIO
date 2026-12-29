import ArgumentParser
import Foundation
import PhoneIOHelperKit

struct Projects: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Chooses the folders whose sessions and files a call may draw on.",
    discussion: """
      A call sends the agent’s last message, and the files you ask about, to the voice service. \
      Nothing from a folder leaves the Mac until you add it here.
      """,
    subcommands: [List.self, Add.self, Remove.self],
    defaultSubcommand: List.self
  )

  private static func path(of folder: String?) -> String {
    URL(fileURLWithPath: folder ?? FileManager.default.currentDirectoryPath).standardizedFileURL
      .path
  }

  private static func print(_ folders: [String]) {
    guard !folders.isEmpty else {
      Swift.print(String(localized: "No folders are shared with calls."))
      return
    }
    folders.sorted().forEach { Swift.print($0) }
  }

  struct List: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Lists the folders calls may draw on."
    )

    func run() async throws {
      Projects.print(try await HelperClient().projects())
    }
  }

  struct Add: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Lets calls draw on a folder.")

    @Argument(help: "The project’s folder; the current folder when omitted.")
    var folder: String?

    func run() async throws {
      Projects.print(try await HelperClient().setProject(Projects.path(of: folder), isShared: true))
    }
  }

  struct Remove: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Stops calls from drawing on a folder."
    )

    @Argument(help: "The project’s folder; the current folder when omitted.")
    var folder: String?

    func run() async throws {
      Projects.print(
        try await HelperClient().setProject(Projects.path(of: folder), isShared: false)
      )
    }
  }
}
