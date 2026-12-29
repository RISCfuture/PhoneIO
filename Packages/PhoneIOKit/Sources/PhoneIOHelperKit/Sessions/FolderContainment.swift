import Foundation

extension String {
  /// This folder's path with symbolic links followed and `.` and `..` worked out.
  var resolvedFolder: String {
    URL(fileURLWithPath: self).resolvingSymlinksInPath().standardizedFileURL.path
  }

  /// Whether this folder is `other` or lies inside it.
  func isFolder(within other: String) -> Bool {
    guard !isEmpty, !other.isEmpty else { return false }
    let (folder, other) = (resolvedFolder, other.resolvedFolder)
    return folder == other || folder.hasPrefix(other.hasSuffix("/") ? other : other + "/")
  }
}
