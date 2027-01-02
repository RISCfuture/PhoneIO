public import Foundation

/// An instruction for a coding agent, worded during a call and awaiting the person's go-ahead.
public struct InstructionDraft: Codable, Sendable, Equatable, Identifiable {
  public let id: UUID

  /// The instruction exactly as it will be sent.
  public let text: String

  /// Why sending takes more than a spoken yes, if it does.
  public let risk: InstructionRisk?

  /// Whether sending takes a tap on the unlocked phone, confirmed with Face ID or a passcode.
  public let needsTap: Bool

  /// Creates a draft and judges its risk.
  ///
  /// - Parameters:
  ///   - id: The draft's identifier.
  ///   - text: The instruction exactly as it will be sent.
  ///   - question: What the agent asked, if the draft rests on it. It counts toward
  ///     the risk and is not kept.
  public init(id: UUID = UUID(), text: String, answering question: String? = nil) {
    self.id = id
    self.text = text
    risk = InstructionRisk(of: text, answering: question)
    needsTap = risk != nil
  }
}
