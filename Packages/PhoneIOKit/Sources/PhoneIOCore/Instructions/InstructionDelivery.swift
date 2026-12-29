public import Foundation

/// How far a drafted instruction has come on its way from the phone to a coding agent.
///
/// Each tap on Send that counts begins an attempt, and only news of the attempt under way changes
/// anything, so what is left of an earlier one cannot disturb the next. The helper's confirmation
/// counts whenever it arrives, even for an instruction already given up on.
public struct InstructionDelivery: Sendable, Equatable {
  public let draft: InstructionDraft

  public private(set) var state: State = .ready

  private var attempt: Attempt?

  /// Whether the attempt under way has left the phone, so the helper may act on it.
  private var isHandedOver = false

  public init(of draft: InstructionDraft) {
    self.draft = draft
  }

  /// Begins sending the instruction.
  ///
  /// - Returns: The attempt; `nil` while another is under way and once the instruction is sent.
  public mutating func begin() -> Attempt? {
    guard state.allowsSending else { return nil }
    let attempt = Attempt()
    (self.attempt, state, isHandedOver) = (attempt, .sending, false)
    return attempt
  }

  public func isUnderWay(_ attempt: Attempt) -> Bool {
    self.attempt == attempt
  }

  /// Notes that the tap is on its way to the helper.
  public mutating func handOver(_ attempt: Attempt) {
    if isUnderWay(attempt) { isHandedOver = true }
  }

  /// Notes that the helper is taking its time to confirm.
  public mutating func keepWaiting(for attempt: Attempt) {
    if isUnderWay(attempt) { state = .awaitingConfirmation }
  }

  public mutating func fail(_ attempt: Attempt, because failure: Failure) {
    if isUnderWay(attempt) { giveUp(because: failure) }
  }

  /// Gives up on the attempt under way, if there is one, because the connection dropped.
  ///
  /// An attempt that had left the phone may still reach the agent, so it counts as unconfirmed.
  public mutating func loseHelper() {
    if attempt != nil { giveUp(because: isHandedOver ? .unconfirmed : .helperUnreachable) }
  }

  /// Notes the helper's word that it did not send the instruction.
  public mutating func refuse() {
    if attempt != nil { giveUp(because: .refused) }
  }

  /// Notes the helper's word that the instruction reached the agent.
  public mutating func confirm() {
    (attempt, state) = (nil, .sent)
  }

  private mutating func giveUp(because failure: Failure) {
    (attempt, state) = (nil, .notSent(failure))
  }

  public enum State: Sendable, Equatable {
    /// Awaiting the person's go-ahead.
    case ready

    case sending

    /// Sending, but the helper has yet to confirm it after longer than that usually takes.
    case awaitingConfirmation

    case sent

    /// The last attempt came to nothing; the person can try again.
    case notSent(Failure)

    /// Whether a tap on Send counts.
    public var allowsSending: Bool {
      switch self {
        case .ready, .notSent: true
        case .sending, .awaitingConfirmation, .sent: false
      }
    }
  }

  /// Why an instruction was not sent.
  public enum Failure: Sendable, Equatable {
    /// The phone could not verify the person.
    case notAuthenticated

    case helperUnreachable

    /// The helper never confirmed that it sent the instruction.
    case unconfirmed

    /// The helper or the session turned the instruction down.
    case refused
  }

  /// One go at sending the instruction.
  public struct Attempt: Sendable, Equatable {
    private let id = UUID()
  }
}
