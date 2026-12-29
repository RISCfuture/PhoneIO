public import Foundation
public import PhoneIOCore

/**
 The instructions worded during calls, kept on disk so that one the person has not yet sent
 outlives a call that was cut off, a phone app that quit, or a helper that restarted.

 The phone sends such a draft later by naming it, so what reaches the session is always the text
 the helper wrote and read out. A draft is forgotten once it has waited too long to still be wanted.
 */
public actor DraftLedger {
  /// How long a draft can still be sent.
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

  /// Creates a ledger kept in the helper's folder.
  public init(paths: HelperPaths) {
    file = paths.drafts
  }

  /// Creates a ledger that keeps nothing on disk, for tests and previews.
  public init() {
    file = nil
  }

  /// The draft with this identifier, if it can still be sent or has been.
  func entry(for id: UUID, at date: Date = .now) -> Entry? {
    fresh(at: date).first { $0.draft.id == id }
  }

  func record(_ entry: Entry, at date: Date = .now) {
    save(fresh(at: date).filter { $0.draft.id != entry.draft.id } + [entry])
  }

  func markDelivered(_ id: UUID) {
    save(
      entries.map { entry in
        var entry = entry
        if entry.draft.id == id { entry.isDelivered = true }
        return entry
      }
    )
  }

  /// Forgets a draft the person turned down.
  func withdraw(_ id: UUID) {
    guard entries.contains(where: { $0.draft.id == id }) else { return }
    save(entries.filter { $0.draft.id != id })
  }

  private func fresh(at date: Date) -> [Entry] {
    entries.filter { date.timeIntervalSince($0.draftedAt) < Self.shelfLife }
  }

  private func save(_ entries: [Entry]) {
    loaded = entries
    guard let file else { return }
    try? JSONEncoder().encode(entries).write(to: file, options: [.atomic, .completeFileProtection])
    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
  }

  /// A draft and the session and turn it answers.
  struct Entry: Codable, Sendable, Equatable {
    let draft: InstructionDraft
    let session: SessionKey
    let turnID: String?

    /// The answers the draft stands for, when the session is paused on a multiple-choice question.
    let answers: [String]?
    let draftedAt: Date
    var isDelivered = false

    var request: ReplyRequest {
      .init(session: session, turnID: turnID, text: draft.text, answers: answers)
    }
  }
}
