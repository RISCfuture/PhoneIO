import Foundation
import PhoneIOCore

/// Why a call placed from the watch ended without the person's doing.
enum WatchCallFailure: LocalizedError {
  case microphoneDenied
  case couldNotStart
  case couldNotConnect
  case connectionLost
  case voiceUnavailable
  case busy
  case spendingLimitReached

  var errorDescription: String? {
    switch self {
      case .microphoneDenied: String(localized: "PhoneIO can’t hear you.")
      case .connectionLost: String(localized: "The call was cut off.")
      case .couldNotStart, .couldNotConnect, .voiceUnavailable, .busy, .spendingLimitReached:
        String(localized: "Couldn’t connect the call.")
    }
  }

  var failureReason: String? {
    switch self {
      case .microphoneDenied:
        String(localized: "Allow the microphone for PhoneIO in the Watch app’s privacy settings.")
      case .couldNotStart: String(localized: "This watch didn’t let the call start.")
      case .couldNotConnect: String(localized: "Your Mac didn’t answer in time.")
      case .connectionLost: String(localized: "The connection to the agent was lost.")
      case .voiceUnavailable: String(localized: "Your Mac couldn’t reach the voice service.")
      case .busy: String(localized: "Another call is already under way.")
      case .spendingLimitReached:
        String(localized: "Today’s calls have reached the spending limit set on your Mac.")
    }
  }

  /// The failure a helper's ending of the call amounts to; `nil` when the call simply ran its course.
  init?(_ cancellation: CallCancellation, while phase: WatchCall.Phase) {
    switch cancellation {
      case .voiceUnavailable: self = .voiceUnavailable
      case .busy: self = .busy
      case .spendingLimitReached: self = .spendingLimitReached
      case .voiceEnded, .phoneUnreachable: self = .connectionLost
      case .unanswered:
        switch phase {
          case .ringing: return nil
          case .connecting: self = .couldNotConnect
          case .talking: self = .connectionLost
        }
      case .returnedToMac, .noLongerNeeded, .instructionSent, .answeredElsewhere,
        .declinedElsewhere:
        return nil
    }
  }
}
