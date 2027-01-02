public import Foundation

/// An instruction the phone was shown during a call, which no session is yet known to have taken.
public struct UnsentInstruction: Codable, Sendable, Equatable, Identifiable {
  public let draft: InstructionDraft

  /// The call it was drafted in, which the helper's word about it names.
  public let call: CallID

  /// The session it is for, when the helper had said which.
  public let session: SessionKey?
  public let draftedAt: Date

  /// Where it stands with the helper.
  public internal(set) var standing = Standing.waiting

  public var id: InstructionDraft.ID { draft.id }

  public enum Standing: String, Codable, Sendable {
    /// The person has not said to send it.
    case waiting

    /// The person said to send it, and it goes as soon as the helper can be reached.
    case sending

    /// The helper would not send it.
    case refused
  }
}

/**
 The instructions the phone holds until a session takes them, so that a call that is cut off or an
 app that quits loses none of them.

 The phone keeps this on disk. One the person already said to send goes again whenever the helper
 is reached; the rest are offered for sending once their call is over. An instruction that calls
 for Face ID is never sent on a remembered tap.
 */
public struct UnsentInstructions: Codable, Sendable, Equatable {
  /// How long an instruction is kept, which is as long as the helper will still send it.
  public static let shelfLife: TimeInterval = 2 * 60 * 60

  public private(set) var all: [UnsentInstruction] = []

  /// The instructions to send again now that the helper is reached.
  public var toResend: [UnsentInstruction] { all.filter { $0.standing == .sending } }

  /// When the longest-kept instruction comes due; `nil` when there are none.
  public var nextExpiry: Date? { all.map { $0.draftedAt + Self.shelfLife }.min() }

  public init() {}

  private static func isExpired(_ instruction: UnsentInstruction, at date: Date) -> Bool {
    date.timeIntervalSince(instruction.draftedAt) >= shelfLife
  }

  /// The instructions to offer the person, which are those of calls that are over.
  public func leftovers(besides live: CallID?, at date: Date = .now) -> [UnsentInstruction] {
    all.filter { $0.call != live && !Self.isExpired($0, at: date) }
  }

  /// Takes the draft the helper shows, in place of any earlier one of the same call.
  public mutating func take(
    _ draft: InstructionDraft,
    in call: CallID,
    for session: SessionKey?,
    at date: Date = .now
  ) {
    purgeExpired(at: date)
    all.removeAll { $0.call == call }
    all.append(.init(draft: draft, call: call, session: session, draftedAt: date))
  }

  /// Forgets the instructions that have been kept for the shelf life.
  public mutating func purgeExpired(at date: Date = .now) {
    all.removeAll { Self.isExpired($0, at: date) }
  }

  /// Notes that the person said to send an instruction, unless sending it takes Face ID each time.
  public mutating func markSending(_ id: InstructionDraft.ID) {
    update(id) { $0.standing = $0.draft.needsTap ? .waiting : .sending }
  }

  public mutating func markRefused(_ id: InstructionDraft.ID) {
    update(id) { $0.standing = .refused }
  }

  /// Forgets an instruction a session took, or that the person or the helper dropped.
  public mutating func remove(_ id: InstructionDraft.ID) {
    all.removeAll { $0.id == id }
  }

  /// Forgets what the person left unsent in a call they chose to end.
  public mutating func abandon(call: CallID) {
    all.removeAll { $0.call == call && $0.standing != .sending }
  }

  private mutating func update(
    _ id: InstructionDraft.ID,
    _ change: (inout UnsentInstruction) -> Void
  ) {
    guard let index = all.firstIndex(where: { $0.id == id }) else { return }
    change(&all[index])
  }
}
