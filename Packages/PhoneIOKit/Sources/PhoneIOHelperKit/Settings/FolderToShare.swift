public import Foundation

/// A folder the person is about to share with calls, and how much sharing it would take in.
public struct FolderToShare: Sendable, Hashable, Identifiable {
  /// The folders macOS keeps in every home, which hold far more than one project.
  private static let standardFolders: Set<String> = [
    "Applications", "Desktop", "Documents", "Downloads", "Library", "Movies", "Music", "Pictures",
    "Public"
  ]

  /// The folder itself, with symbolic links followed: what a call could read.
  public let path: String

  public let breadth: Breadth

  public var id: String { path }

  public init(_ folder: String) {
    self.init(folder, home: URL.homeDirectory.path(percentEncoded: false))
  }

  init(_ folder: String, home: String) {
    path = folder.trueFolder
    breadth = Self.breadth(of: folder.trueFolder, home: home.trueFolder)
  }

  private static func breadth(of path: String, home: String) -> Breadth {
    let url = URL(filePath: path, directoryHint: .isDirectory)
    if home.isFolder(within: path) || url.isVolume { return .refused }
    let isInRoot = url.pathComponents.count <= 2
    return isInRoot || isBroad(url, inHome: home) ? .broad : .project
  }

  /// Whether the folder is one of the home folder's standard or hidden ones, or anywhere in its
  /// Library, where apps keep their data.
  private static func isBroad(_ url: URL, inHome home: String) -> Bool {
    if url.path.isFolder(within: home + "/Library") { return true }
    guard url.deletingLastPathComponent().path.resolvedFolder == home else { return false }
    let name = url.lastPathComponent
    return name.hasPrefix(".") || standardFolders.contains(name)
  }

  /// - Throws: ``FolderSharingError`` when the folder holds too much ever to share.
  public func check() throws(FolderSharingError) {
    if breadth == .refused { throw .tooMuch(path) }
  }

  public enum Breadth: Sendable {
    /// Nothing marks the folder as more than a project.
    case project

    /// The folder usually holds far more than a project, so sharing it takes a second look.
    case broad

    /// The folder is a whole disk, the home folder or a folder around it.
    case refused
  }
}

/// Why a folder could not be shared with calls.
public enum FolderSharingError: LocalizedError, Equatable {
  /// The folder is a disk, the home folder or a folder around it.
  case tooMuch(String)

  public var errorDescription: String? {
    String(localized: "Couldn’t share the folder with calls.", bundle: .module)
  }

  public var failureReason: String? {
    switch self {
      case .tooMuch(let path):
        String(
          localized: "\(path) holds far more than a project, and a call could read all of it.",
          bundle: .module
        )
    }
  }

  public var recoverySuggestion: String? {
    String(localized: "Share the project’s own folder instead.", bundle: .module)
  }
}

extension String {
  /// This folder's path as the disk spells it, with symbolic links followed.
  fileprivate var trueFolder: String {
    let resolved = resolvedFolder
    let values = try? URL(filePath: resolved).resourceValues(forKeys: [.canonicalPathKey])
    return values?.canonicalPath?.resolvedFolder ?? resolved
  }
}

extension URL {
  fileprivate var isVolume: Bool {
    (try? resourceValues(forKeys: [.isVolumeKey]))?.isVolume ?? false
  }
}
