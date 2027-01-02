import Foundation
import PhoneIOCore

/// The call the watch is placing or carrying.
nonisolated struct WatchCall: Identifiable {
  let id: CallID
  var phase: Phase
  var isMuted = false

  /// Why the call is quiet, when the helper has said so.
  var lull: CallLull?

  /// The latest instruction drafted and how far sending it has come.
  private(set) var delivery: InstructionDelivery?

  var draft: InstructionDraft? { delivery?.draft }

  init(id: CallID, phase: Phase = .connecting) {
    self.id = id
    self.phase = phase
  }

  mutating func take(_ draft: InstructionDraft) {
    delivery = InstructionDelivery(of: draft)
  }

  /// Begins sending the draft on the person's tap.
  ///
  /// - Returns: Whether the tap counts: not while another is on its way, nor once the draft is
  ///   sent.
  mutating func beginSending() -> Bool {
    guard let attempt = delivery?.begin() else { return false }
    delivery?.handOver(attempt)
    return true
  }

  /// Marks the draft as sent, unless a newer one has taken its place.
  ///
  /// - Parameter id: The draft that was sent; `nil` means the latest one.
  mutating func confirmSent(_ id: InstructionDraft.ID?) {
    if id == nil || id == draft?.id { delivery?.confirm() }
  }

  mutating func refuse(_ id: InstructionDraft.ID) {
    if id == draft?.id { delivery?.refuse() }
  }

  mutating func withdraw(_ id: InstructionDraft.ID) {
    if id == draft?.id { delivery = nil }
  }

  enum Phase {
    case ringing
    case connecting
    case talking
  }
}
