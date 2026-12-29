public import Foundation
public import PhoneIOCore

/**
 The instructions handed to the helper that no session is yet known to have taken, kept on disk so
 that a helper that quits while one is on its way still delivers it.

 An instruction leaves once its session takes or refuses it. One left behind by a helper that quit
 is handed over when its session next asks for a command, unless it has waited too long to still
 be wanted.
 */
public actor InstructionOutbox {
  /// How long an instruction is still worth delivering.
  static let shelfLife: TimeInterval = 2 * 60 * 60

  private let file: URL?
  private var loaded: [Entry]?

  private var entries: [Entry] {
    if let loaded { return loaded }
    let entries =
      file.flatMap { try? Data(contentsOf: $0) }
      .flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    loaded = entries
    return entries
  }

  /// Creates an outbox kept in the helper's folder.
  public init(paths: HelperPaths) {
    file = paths.outbox
  }

  /// Creates an outbox that keeps nothing on disk, for tests and previews.
  public init() {
    file = nil
  }

  /// The instructions a helper that quit left undelivered, which are still worth delivering.
  func undelivered(at date: Date = .now) -> [Entry] {
    let fresh = entries.filter { date.timeIntervalSince($0.queuedAt) < Self.shelfLife }
    if fresh.count != entries.count { save(fresh) }
    return fresh
  }

  /// Takes out what a helper that quit left undelivered, so that it is handed over once at most.
  /// One that called for Face ID is dropped: that go-ahead was for the moment it was given.
  func takeUndelivered(at date: Date = .now) -> [Entry] {
    let left = undelivered(at: date)
    save([])
    return left.filter { InstructionRisk(of: $0.text) == nil }
  }

  func add(_ entry: Entry) {
    save(entries + [entry])
  }

  func remove(_ id: UUID) {
    guard entries.contains(where: { $0.id == id }) else { return }
    save(entries.filter { $0.id != id })
  }

  private func save(_ entries: [Entry]) {
    loaded = entries
    guard let file else { return }
    try? JSONEncoder().encode(entries).write(to: file, options: [.atomic, .completeFileProtection])
    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
  }

  /// An instruction on its way to a Claude Code session.
  struct Entry: Codable, Sendable, Equatable {
    /// The command that carries it, which the session's report names.
    let id: UUID
    let session: SessionKey
    let text: String
    let queuedAt: Date
  }
}
