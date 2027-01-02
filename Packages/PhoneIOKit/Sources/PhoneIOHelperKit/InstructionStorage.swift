import Foundation

/**
 A file holding what only its owner may read, which is absent while there is nothing to hold.

 The file stays readable while the Mac is locked, which is when a helper at work for someone who is
 away reads and purges it.
 */
struct PrivateFile<Value: Codable> {
  private static var ownerOnly: Int { 0o600 }

  let url: URL

  /// What the file holds; `nil` when there is no file, or it cannot be understood.
  func load() -> Value? {
    (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
  }

  /// Replaces what the file holds, or removes the file when there is nothing to hold.
  func save(_ value: Value?) {
    guard let value else {
      try? FileManager.default.removeItem(at: url)
      return
    }
    try? JSONEncoder().encode(value)
      .write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    try? FileManager.default.setAttributes(
      [.posixPermissions: Self.ownerOnly],
      ofItemAtPath: url.path
    )
  }
}

/// A store of instructions, none of which it keeps for longer than its shelf life.
protocol ExpiringStore: Actor {
  /// How long the store keeps an instruction.
  static var shelfLife: TimeInterval { get }

  /// Removes, from memory and from disk, what has been kept for the shelf life.
  ///
  /// - Returns: When the next of what is left comes due; `nil` when nothing is left.
  @discardableResult
  func purgeExpired(at date: Date) -> Date?
}

extension ExpiringStore {
  /// Purges at once, and again as each instruction comes due, until the task is cancelled.
  func keepPurged() async {
    while !Task.isCancelled {
      // Whatever is added during the wait comes due no sooner than a shelf life from now.
      let next = purgeExpired(at: .now) ?? .now + Self.shelfLife
      try? await Task.sleep(for: .seconds(max(next.timeIntervalSinceNow, 0)))
    }
  }
}
