public import Foundation

/// Why the mod or the hooks could not be installed.
public enum InstallationError: LocalizedError, Equatable {
  case unreadable(URL, String)
  case modMissing(URL)

  /// The file was edited after the person was shown what would change in it.
  case changedSinceReview(URL)

  public var errorDescription: String? {
    String(localized: "Couldn’t update the agent configuration.", bundle: .module)
  }

  public var failureReason: String? {
    switch self {
      case let .unreadable(file, detail):
        String(localized: "\(file.path) couldn’t be read as JSON: \(detail)", bundle: .module)
      case .modMissing(let folder):
        String(localized: "The Claude Code mod wasn’t found at \(folder.path).", bundle: .module)
      case .changedSinceReview(let file):
        String(
          localized: "\(file.path) was edited after these changes were worked out.",
          bundle: .module
        )
    }
  }

  public var recoverySuggestion: String? {
    switch self {
      case .changedSinceReview:
        String(localized: "Try again to review the changes as they are now.", bundle: .module)
      case .unreadable, .modMissing: nil
    }
  }
}
