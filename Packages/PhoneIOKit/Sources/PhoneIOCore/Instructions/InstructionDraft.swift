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

  public init(id: UUID = UUID(), text: String) {
    self.id = id
    self.text = text
    risk = InstructionRisk(of: text)
    needsTap = risk != nil
  }
}
