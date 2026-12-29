import Foundation
import PhoneIOCore

/// Something a session did, in terms common to every agent product.
enum SessionEvent: Sendable, Equatable {
  /// The session's process began. `isFresh` is false when it resumed or reloaded a conversation
  /// already under way, whose past the helper may not have seen.
  case started(isFresh: Bool)
  case becameBusy
  case becameQuiet
  case turnFinished(FinishedTurn)

  /// A prompt entered the session. `isFromPerson` is false for one another program submitted.
  case prompted(isFromPerson: Bool, text: String? = nil)

  /// The agent paused its turn on a multiple-choice question.
  case asked(PendingAsk)

  /// The question was answered or withdrawn, and the turn goes on.
  case askSettled

  /// The person stopped the session.
  case stopped

  case ended
}
