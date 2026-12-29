import Foundation
import Observation
import PhoneIOHelperKit

/// Puts the `phoneio` command on the person’s `PATH` and reports where it is.
@Observable
final class CommandLineToolModel {
  private static let toolName = "phoneio"

  /// The preference that remembers the folder the person chose.
  private static let folderKey = "commandLineToolFolder"

  private static var bundledTool: URL {
    (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appending(path: toolName)
  }

  /// Where the command is installed, if it is.
  private(set) var installed: URL?

  /// The Terminal command that installs the tool where the person may not write.
  private(set) var administratorCommand: String?

  /// A link to some other command that the person is asked to give up, if any.
  var replacement: Replacement?

  var failure: Failure?

  private let defaultFolder: URL
  private let link = CommandLineToolLink(tool: bundledTool)

  /// The folder offered first: the one chosen last, or else the usual one.
  private(set) var folder: URL

  init(defaultFolder: URL) {
    self.defaultFolder = defaultFolder
    folder =
      LaunchEnvironment.defaults.string(forKey: Self.folderKey)
      .map { URL(filePath: $0, directoryHint: .isDirectory) } ?? defaultFolder
  }

  func refresh() {
    installed = link.installed(in: folder) ?? link.installed(in: defaultFolder)
    if installed != nil { administratorCommand = nil }
  }

  /// Whether the command can be installed from where the app is; `failure` says why not.
  func canInstall() -> Bool {
    do {
      try link.checkAppIsInstalled()
      return true
    } catch {
      failure = Failure(error)
      return false
    }
  }

  /// - Parameter replacesOthers: Whether the person agreed to replace another command’s link.
  func install(in folder: URL, replacesOthers: Bool = false) {
    administratorCommand = nil
    do {
      installed = try link.install(in: folder, replacesOthers: replacesOthers)
      remember(folder)
    } catch .needsAdministrator(let command) {
      administratorCommand = command
      remember(folder)
    } catch let .linkedElsewhere(link, destination) {
      replacement = .init(folder: folder, link: link, destination: destination)
    } catch {
      failure = Failure(error)
    }
  }

  private func remember(_ folder: URL) {
    self.folder = folder
    LaunchEnvironment.defaults.set(folder.path(percentEncoded: false), forKey: Self.folderKey)
  }

  /// A link in the way of the command’s own.
  struct Replacement {
    let folder: URL
    let link: URL

    /// Where the link leads now.
    let destination: String
  }
}
