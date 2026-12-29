import Foundation
import Observation
import PhoneIOCore

/// Keeps the instructions no session has yet taken in a file, so they outlive the app.
@Observable
final class UnsentInstructionStore {
  /// The file a real launch keeps them in.
  static var standardFile: URL {
    URL.applicationSupportDirectory.appending(path: "unsent-instructions.json")
  }

  private(set) var instructions: UnsentInstructions

  @ObservationIgnored private let file: URL?

  /// - Parameter file: Where to keep the instructions; `nil` to keep them only in memory.
  init(file: URL?) {
    self.file = file
    instructions =
      file.flatMap { try? Data(contentsOf: $0) }
      .flatMap { try? JSONDecoder().decode(UnsentInstructions.self, from: $0) } ?? .init()
  }

  func change(_ change: (inout UnsentInstructions) -> Void) {
    var changed = instructions
    change(&changed)
    guard changed != instructions else { return }
    instructions = changed
    save()
  }

  /// Writes the file so that it can be read whenever the phone has been unlocked since it started,
  /// which is when a call can arrive.
  private func save() {
    guard let file else { return }
    try? FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    try? JSONEncoder().encode(instructions)
      .write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
  }
}
