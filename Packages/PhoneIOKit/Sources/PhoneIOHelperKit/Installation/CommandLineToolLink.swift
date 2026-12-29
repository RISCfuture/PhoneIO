public import Foundation

/// Puts the `phoneio` command inside the helper app on the person's `PATH`.
///
/// The command is linked rather than copied: it reads the mod and its messages from the app it
/// lives in, and a link always runs the version that is installed.
public struct CommandLineToolLink: Sendable {
  /// The folder offered first, which every shell searches.
  public static let defaultFolder = URL(filePath: "/usr/local/bin", directoryHint: .isDirectory)

  private static let otherFolders = [
    URL(filePath: "/opt/homebrew/bin", directoryHint: .isDirectory),
    URL.homeDirectory.appending(path: ".local/bin", directoryHint: .isDirectory),
    URL.homeDirectory.appending(path: "bin", directoryHint: .isDirectory)
  ]

  /// The path from an app's bundle to the command, bundle included.
  private static let bundledPathLength = 4

  /// Where macOS runs a downloaded app from when it was never moved.
  private static let translocationFolder = "AppTranslocation"

  private let tool: URL
  private let downloads: URL

  /// - Parameter tool: The command inside the app.
  public init(tool: URL) {
    self.init(tool: tool, downloads: .downloadsDirectory)
  }

  init(tool: URL, downloads: URL) {
    self.tool = tool
    self.downloads = downloads
  }

  /// Quotes a path so that a shell takes it as one word, whatever it contains.
  private static func quoted(_ url: URL) -> String {
    "'" + url.path(percentEncoded: false).replacing("'", with: #"'\''"#) + "'"
  }

  /// The link to this app's command, looked for in `folder` and then in the usual places.
  public func installed(in folder: URL? = nil) -> URL? {
    ([folder, Self.defaultFolder].compactMap(\.self) + Self.otherFolders)
      .map(link)
      .first(where: isOurs)
  }

  /// Makes sure the app is somewhere it will stay, since a link to the command would otherwise
  /// soon lead nowhere.
  ///
  /// - Throws: ``CommandLineToolError/appIsTemporary`` when it is not.
  public func checkAppIsInstalled() throws(CommandLineToolError) {
    let volume = try? tool.resourceValues(forKeys: [.volumeIsReadOnlyKey])
    if volume?.volumeIsReadOnly == true
      || tool.path.isFolder(within: downloads.path)
      || tool.pathComponents.contains(Self.translocationFolder)
    {
      throw .appIsTemporary
    }
  }

  /// Links the command into `folder`, replacing a link that this app left there earlier. When it
  /// fails, whatever was there is still there.
  ///
  /// - Parameters:
  ///   - folder: The folder to put the link in.
  ///   - replacesOthers: Whether to replace a link to some other command, too.
  /// - Returns: Where the link is.
  @discardableResult
  public func install(
    in folder: URL,
    replacesOthers: Bool = false
  ) throws(CommandLineToolError) -> URL {
    try checkAppIsInstalled()
    let link = link(in: folder)
    try checkIsFree(link, replacesOthers: replacesOthers)
    do {
      try replace(link)
    } catch {
      throw needsAdministrator(folder)
        ? .needsAdministrator(command: administratorCommand(for: folder))
        : .failed(error.localizedDescription)
    }
    return link
  }

  /// The Terminal command that does what ``install(in:)`` does, as an administrator.
  func administratorCommand(for folder: URL) -> String {
    "sudo mkdir -p \(Self.quoted(folder)) && sudo ln -sfn \(Self.quoted(tool)) \(Self.quoted(link(in: folder)))"
  }

  private func checkIsFree(_ link: URL, replacesOthers: Bool) throws(CommandLineToolError) {
    if let destination = destination(of: link) {
      guard replacesOthers || leadsToThisCommand(destination) else {
        throw .linkedElsewhere(link, destination: destination)
      }
    } else if FileManager.default.fileExists(atPath: link.path) {
      throw .occupied(link)
    }
  }

  /// Makes the new link beside the old one and moves it over that in one step.
  private func replace(_ link: URL) throws {
    let files = FileManager.default
    let candidate = link.deletingLastPathComponent().appending(
      path: ".phoneio-\(UUID().uuidString)"
    )
    try files.createSymbolicLink(at: candidate, withDestinationURL: tool)
    guard unsafe rename(candidate.path, link.path) == 0 else {
      let failure = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
      try? files.removeItem(at: candidate)
      throw failure
    }
  }

  private func link(in folder: URL) -> URL {
    folder.appending(path: tool.lastPathComponent, directoryHint: .notDirectory)
  }

  private func isOurs(_ link: URL) -> Bool {
    destination(of: link) != nil
      && link.resolvingSymlinksInPath().path == tool.resolvingSymlinksInPath().path
  }

  /// Whether a link leads to the command inside a copy of this app, wherever that copy is or was.
  private func leadsToThisCommand(_ destination: String) -> Bool {
    URL(filePath: destination).pathComponents.suffix(Self.bundledPathLength)
      == tool.pathComponents.suffix(Self.bundledPathLength)
  }

  /// Where a link leads, whether or not anything is there; `nil` for what is not a link.
  private func destination(of link: URL) -> String? {
    try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)
  }

  /// Whether the folder is out of the person's reach: closed to them, or not there to write in.
  private func needsAdministrator(_ folder: URL) -> Bool {
    !FileManager.default.isWritableFile(atPath: folder.path)
  }
}

/// Why the `phoneio` command could not be put on the `PATH`.
public enum CommandLineToolError: LocalizedError, Equatable {
  /// The folder is not the person's to write in; `command` does the job in Terminal.
  case needsAdministrator(command: String)

  /// Something that is not a link already has the command's name.
  case occupied(URL)

  /// A link to some other command already has the command's name.
  case linkedElsewhere(URL, destination: String)

  /// The app runs from a disk image or the Downloads folder.
  case appIsTemporary

  case failed(String)

  public var errorDescription: String? {
    String(localized: "Couldn’t install the command-line tool.", bundle: .module)
  }

  public var failureReason: String? {
    switch self {
      case .needsAdministrator:
        String(localized: "That folder needs administrator access.", bundle: .module)
      case .occupied(let file):
        String(localized: "There is already a file at \(file.path).", bundle: .module)
      case let .linkedElsewhere(link, destination):
        String(localized: "\(link.path) already leads to \(destination).", bundle: .module)
      case .appIsTemporary:
        String(
          localized:
            "PhoneIO Helper is running from a disk image or the Downloads folder, and the command stops working when the app goes.",
          bundle: .module
        )
      case .failed(let detail): detail
    }
  }

  public var recoverySuggestion: String? {
    switch self {
      case .needsAdministrator:
        String(localized: "Run the command in Terminal instead.", bundle: .module)
      case .appIsTemporary:
        String(
          localized: "Move PhoneIO Helper to the Applications folder, open it there and try again.",
          bundle: .module
        )
      case .occupied, .linkedElsewhere:
        String(localized: "Move the file away, or choose another folder.", bundle: .module)
      case .failed: nil
    }
  }
}
