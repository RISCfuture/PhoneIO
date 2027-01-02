public import Foundation
public import PhoneIOCore

/**
 The instructions worded during calls, kept on disk so that one the person has not yet sent
 outlives a call that was cut off, a phone app that quit, or a helper that restarted.

 The phone sends such a draft later by naming it, so what reaches the session is always the text
 the helper wrote and read out. The text of a draft goes once it is delivered, leaving only its
 identifier, by which it is not delivered again. A draft is forgotten altogether once it has waited
 too long to still be wanted.
 */
public actor DraftLedger: ExpiringStore {
  /// How long a draft can still be sent.
  static let shelfLife: TimeInterval = 2 * 60 * 60

  private let file: PrivateFile<Contents>?
  private var loaded: Contents?

  /// The drafts on their way to a session.
  private var underWay: Set<UUID> = []

  private var contents: Contents {
    if let loaded { return loaded }
    let contents = file?.load() ?? .init()
    loaded = contents
    return contents
  }

  /// Creates a ledger kept in the helper's folder.
  public init(paths: HelperPaths) {
    file = .init(url: paths.drafts)
  }

  /// Creates a ledger that keeps nothing on disk, for tests and previews.
  public init() {
    file = nil
  }

  /// Where the draft with this identifier stands, if it can still be sent or has been.
  func standing(of id: UUID, at date: Date = .now) -> Standing? {
    let fresh = fresh(at: date)
    if fresh.delivered.contains(where: { $0.id == id }) { return .delivered }
    return fresh.unsent.first { $0.draft.id == id }.map(Standing.unsent)
  }

  func record(_ entry: Entry, at date: Date = .now) {
    var contents = fresh(at: date)
    contents.unsent.removeAll { $0.draft.id == entry.draft.id }
    contents.unsent.append(entry)
    save(contents)
  }

  /// Claims a draft for sending, so that nothing else sends it in the meantime. Each claim ends
  /// with ``endDelivery(of:isDelivered:)``.
  ///
  /// - Returns: Whether the caller is to send the draft; `false` while it is on its way and once
  ///   it is delivered.
  func beginDelivery(of id: UUID) -> Bool {
    guard !contents.delivered.contains(where: { $0.id == id }) else { return false }
    return underWay.insert(id).inserted
  }

  /// Notes how sending a draft went; one that was not delivered can be sent again.
  func endDelivery(of id: UUID, isDelivered: Bool) {
    underWay.remove(id)
    if isDelivered { markDelivered(id) }
  }

  /// Forgets a draft the person turned down.
  func withdraw(_ id: UUID) {
    guard contents.unsent.contains(where: { $0.draft.id == id }) else { return }
    var contents = contents
    contents.unsent.removeAll { $0.draft.id == id }
    save(contents)
  }

  @discardableResult
  func purgeExpired(at date: Date) -> Date? {
    let fresh = fresh(at: date)
    save(fresh)
    return fresh.oldest.map { $0 + Self.shelfLife }
  }

  /// Trades a draft's text for a receipt that it was delivered.
  private func markDelivered(_ id: UUID) {
    var contents = contents
    let draftedAt = contents.unsent.first { $0.draft.id == id }?.draftedAt ?? .now
    contents.unsent.removeAll { $0.draft.id == id }
    contents.delivered.append(.init(id: id, draftedAt: draftedAt))
    save(contents)
  }

  private func fresh(at date: Date) -> Contents {
    let isFresh = { date.timeIntervalSince($0) < Self.shelfLife }
    return .init(
      unsent: contents.unsent.filter { isFresh($0.draftedAt) },
      delivered: contents.delivered.filter { isFresh($0.draftedAt) }
    )
  }

  private func save(_ contents: Contents) {
    loaded = contents
    file?.save(contents.oldest == nil ? nil : contents)
  }

  /// Whether a draft still waits to be sent or has been delivered.
  enum Standing: Equatable {
    case unsent(Entry)
    case delivered
  }

  /// A draft and the session and turn it answers.
  struct Entry: Codable, Sendable, Equatable {
    let draft: InstructionDraft
    let session: SessionKey
    let turnID: String?

    /// The answers the draft stands for, when the session is paused on a multiple-choice question.
    let answers: [String]?
    let draftedAt: Date

    var request: ReplyRequest {
      .init(session: session, turnID: turnID, text: draft.text, answers: answers)
    }
  }
  /// What is left of a delivered draft.
  private struct Receipt: Codable {
    let id: UUID
    let draftedAt: Date
  }

  private struct Contents: Codable {
    var unsent: [Entry] = []
    var delivered: [Receipt] = []

    /// When the longest-kept draft was made; `nil` when there are none.
    var oldest: Date? {
      (unsent.map(\.draftedAt) + delivered.map(\.draftedAt)).min()
    }
  }
}
