public import Foundation
public import PhoneIOCore

/**
 The instructions handed to the helper that no session is yet known to have taken, kept on disk so
 that a helper that quits while one is on its way still delivers it.

 An instruction leaves once its session takes or refuses it. One left behind by a helper that quit
 is handed over when its session next asks for a command, unless it has waited too long to still
 be wanted.
 */
public actor InstructionOutbox: ExpiringStore {
  /// How long an instruction is still worth delivering.
  static let shelfLife: TimeInterval = 2 * 60 * 60

  private let file: PrivateFile<[Entry]>?
  private var loaded: [Entry]?

  private var entries: [Entry] {
    if let loaded { return loaded }
    let entries = file?.load() ?? []
    loaded = entries
    return entries
  }

  /// Creates an outbox kept in the helper's folder.
  public init(paths: HelperPaths) {
    file = .init(url: paths.outbox)
  }

  /// Creates an outbox that keeps nothing on disk, for tests and previews.
  public init() {
    file = nil
  }

  /// The instructions a helper that quit left undelivered, which are still worth delivering.
  func undelivered(at date: Date = .now) -> [Entry] {
    purgeExpired(at: date)
    return entries
  }

  /// Takes out what a helper that quit left undelivered, so that it is handed over once at most.
  /// One that called for Face ID is dropped: that go-ahead was for the moment it was given.
  func takeUndelivered(at date: Date = .now) -> [Entry] {
    let left = undelivered(at: date)
    save([])
    return left.filter { $0.risk == nil }
  }

  func add(_ entry: Entry) {
    save(entries + [entry])
  }

  func remove(_ id: UUID) {
    guard entries.contains(where: { $0.id == id }) else { return }
    save(entries.filter { $0.id != id })
  }

  @discardableResult
  func purgeExpired(at date: Date) -> Date? {
    let fresh = entries.filter { date.timeIntervalSince($0.queuedAt) < Self.shelfLife }
    save(fresh)
    return fresh.map(\.queuedAt).min().map { $0 + Self.shelfLife }
  }

  private func save(_ entries: [Entry]) {
    loaded = entries
    file?.save(entries.isEmpty ? nil : entries)
  }

  /// An instruction on its way to a Claude Code session.
  struct Entry: Codable, Sendable, Equatable {
    /// The command that carries it, which the session's report names.
    let id: UUID
    let session: SessionKey
    let text: String

    /// The risk the instruction carries as the answer to the turn it was sent for.
    let risk: InstructionRisk?
    let queuedAt: Date

    init(
      id: UUID,
      session: SessionKey,
      text: String,
      answering question: String? = nil,
      queuedAt: Date
    ) {
      (self.id, self.session, self.text, self.queuedAt) = (id, session, text, queuedAt)
      risk = InstructionRisk(of: text, answering: question)
    }
  }
}
