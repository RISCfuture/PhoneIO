public import Foundation

/// Decides whether a drafted instruction may be sent to a coding agent.
///
/// The voice agent can word an instruction and report that the person agreed, but only this gate
/// releases it: on a plain spoken yes heard after the draft was read out, or on a tap on the phone.
public struct InstructionGate: Sendable {
  /// Whether a spoken yes counts while the phone is locked.
  public var allowsSpokenYesWhileLocked: Bool

  public var isPhoneUnlocked = false

  /// The instruction awaiting a go-ahead.
  public private(set) var draft: InstructionDraft?

  /// What the voice has said since the draft was made, until that amounts to reading it out.
  private var voiceSinceDraft = ""
  private var isDraftReadOut = false

  /// What the person has said since the draft was read out.
  private var speechSinceReadBack = ""

  public init(allowsSpokenYesWhileLocked: Bool = false) {
    self.allowsSpokenYesWhileLocked = allowsSpokenYesWhileLocked
  }

  /// Replaces the draft; whatever the person said about the previous one no longer counts.
  ///
  /// - Parameters:
  ///   - text: The instruction exactly as it will be sent.
  ///   - question: What the agent asked, if the instruction rests on it.
  @discardableResult
  public mutating func propose(
    _ text: String,
    answering question: String? = nil
  ) -> InstructionDraft {
    let draft = InstructionDraft(text: text, answering: question)
    self.draft = draft
    (voiceSinceDraft, isDraftReadOut, speechSinceReadBack) = ("", false, "")
    return draft
  }

  /// Takes in a fragment of what the voice said, which is how the gate knows the person has
  /// heard the draft.
  public mutating func hearVoice(_ fragment: String) {
    guard let draft, !isDraftReadOut else { return }
    voiceSinceDraft += fragment
    guard ReadBack.covers(draft.text, in: voiceSinceDraft) else { return }
    (isDraftReadOut, speechSinceReadBack) = (true, "")
  }

  /// Takes in a fragment of what the person said.
  public mutating func hear(_ fragment: String) {
    speechSinceReadBack += fragment
  }

  /// Answers the voice agent's report that the person agreed aloud.
  public func decideOnSpokenYes() -> Decision {
    guard let draft else { return .refused(.nothingDrafted) }
    if draft.needsTap { return .refused(.needsTap) }
    guard isDraftReadOut else { return .refused(.notReadOut) }
    guard Affirmation.isYes(speechSinceReadBack) else { return .refused(.noPlainYes) }
    return isPhoneUnlocked || allowsSpokenYesWhileLocked ? .send(draft) : .refused(.phoneLocked)
  }

  /// Forgets what the person has said about the draft, for when the voice asks them again
  /// whether to send it: only their answer to that counts.
  public mutating func askAgain() {
    speechSinceReadBack = ""
  }

  /// Answers a tap on Send for the draft the phone was showing.
  ///
  /// - Parameters:
  ///   - id: The draft the phone was showing.
  ///   - isAuthenticated: Whether the phone verified the person with Face ID or a passcode.
  public func decideOnTap(draft id: UUID, isAuthenticated: Bool) -> Decision {
    guard let draft else { return .refused(.nothingDrafted) }
    guard draft.id == id else { return .refused(.draftReplaced) }
    if draft.needsTap, !isAuthenticated { return .refused(.needsTap) }
    return .send(draft)
  }

  /// Forgets the draft once it has been sent.
  public mutating func clear() {
    draft = nil
    (voiceSinceDraft, isDraftReadOut, speechSinceReadBack) = ("", false, "")
  }

  public enum Decision: Sendable, Equatable {
    case send(InstructionDraft)
    case refused(Refusal)
  }

  /// Why an instruction was held back.
  public enum Refusal: String, Sendable {
    case nothingDrafted
    case draftReplaced

    /// The instruction carries an ``InstructionRisk``, so only an authenticated tap sends it.
    case needsTap

    /// The person agreed aloud, but the phone is locked and a spoken yes does not count there.
    case phoneLocked

    /// The voice has not yet read the draft out, so the person cannot have agreed to it.
    case notReadOut

    /// What the person said after the draft was not a plain yes.
    case noPlainYes
  }
}

extension InstructionGate.Refusal: Codable {}
