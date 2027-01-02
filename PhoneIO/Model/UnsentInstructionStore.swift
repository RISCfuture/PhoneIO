import Foundation
import Observation
import PhoneIOCore

/// Keeps the instructions no session has yet taken in a file, so they outlive the app.
///
/// The file is left out of backups, and is absent while there is nothing to keep.
@Observable
final class UnsentInstructionStore {
  /// The file a real launch keeps them in.
  static var standardFile: URL {
    URL.applicationSupportDirectory.appending(path: "unsent-instructions.json")
  }

  /// How long to wait before trying again to read a file that the phone still holds locked.
  private static let readRetry: TimeInterval = 60

  private(set) var instructions = UnsentInstructions()

  @ObservationIgnored private let file: URL?
  @ObservationIgnored private var hasRead = false

  /// - Parameter file: Where to keep the instructions; `nil` to keep them only in memory.
  init(file: URL?) {
    self.file = file
    purgeExpired()
  }

  func change(_ change: (inout UnsentInstructions) -> Void) {
    readIfNeeded()
    var changed = instructions
    change(&changed)
    guard changed != instructions else { return }
    instructions = changed
    save()
  }

  /// Purges at once, and again as each instruction comes due, until the task is cancelled.
  func keepPurged() async {
    while !Task.isCancelled {
      purgeExpired()
      // Whatever is added during the wait comes due no sooner than a shelf life from now.
      let wait =
        hasRead
        ? (instructions.nextExpiry?.timeIntervalSinceNow ?? UnsentInstructions.shelfLife)
        : Self.readRetry
      try? await Task.sleep(for: .seconds(max(wait, 0)))
    }
  }

  private func purgeExpired() {
    readIfNeeded()
    guard hasRead else { return }
    instructions.purgeExpired()
    save()
  }

  /// Takes up what the file holds, once it can be read. A file that is there but cannot be read
  /// is left as it is.
  private func readIfNeeded() {
    guard !hasRead else { return }
    guard let file, FileManager.default.fileExists(atPath: file.path) else {
      hasRead = true
      return
    }
    guard let data = try? Data(contentsOf: file) else { return }
    hasRead = true
    instructions = (try? JSONDecoder().decode(UnsentInstructions.self, from: data)) ?? instructions
  }

  /// Writes the file so that it can be read whenever the phone has been unlocked since it started,
  /// which is when a call can arrive.
  private func save() {
    guard let file else { return }
    guard !instructions.all.isEmpty else {
      try? FileManager.default.removeItem(at: file)
      return
    }
    try? FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    try? JSONEncoder().encode(instructions)
      .write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    excludeFromBackup(file)
  }

  /// Keeps the file out of iCloud and computer backups. Each atomic write replaces the file, and
  /// with it this mark.
  private func excludeFromBackup(_ file: URL) {
    var file = file
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? file.setResourceValues(values)
  }
}
