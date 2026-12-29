import Foundation
import PhoneIOHelperKit

/// Changes to the agents’ configuration that wait for the person’s approval.
struct PendingInstallation: Identifiable {
  let id = UUID()
  let kind: Kind
  let changes: [SettingsChange]

  /// Whether the changes replace ones the person approved after a file had moved on from them.
  var isRevised = false

  var diffs: [FileDiff] {
    changes.map { .init(file: $0.file, diff: $0.diff) }
  }

  enum Kind {
    case install
    case uninstall
  }
}

/// What would change in one configuration file.
struct FileDiff: Identifiable {
  let file: URL
  let diff: String

  var id: URL { file }
}
