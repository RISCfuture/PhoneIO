import Foundation
import PhoneIOCore

/// Why a call the person was on, or had asked for, ended without their doing.
enum CallFailure: LocalizedError {
  /// The system's call interface turned down a call the person placed.
  case couldNotStart

  case couldNotConnect
  case connectionLost
  case voiceUnavailable
  case busy
  case spendingLimitReached

  var errorDescription: String? {
    switch self {
      case .connectionLost: String(localized: "The call was cut off.")
      case .couldNotStart, .couldNotConnect, .voiceUnavailable, .busy, .spendingLimitReached:
        String(localized: "Couldn’t connect the call.")
    }
  }

  var failureReason: String? {
    switch self {
      case .couldNotStart: String(localized: "This iPhone didn’t let the call start.")
      case .couldNotConnect: String(localized: "Your Mac didn’t answer in time.")
      case .connectionLost: String(localized: "The connection to the agent was lost.")
      case .voiceUnavailable: String(localized: "Your Mac couldn’t reach the voice service.")
      case .busy: String(localized: "Another call is already under way.")
      case .spendingLimitReached:
        String(localized: "Today’s calls have reached the spending limit set on your Mac.")
    }
  }

  var recoverySuggestion: String? {
    switch self {
      case .couldNotStart:
        String(localized: "If you’re on another call, end it, then call again.")
      case .couldNotConnect:
        String(
          localized: "Check that your Mac is awake and online, then call again."
        )
      case .connectionLost: String(localized: "Call again to pick up where you left off.")
      case .voiceUnavailable:
        String(localized: "Check the OpenAI key in PhoneIO Helper and your Mac’s connection.")
      case .busy: nil
      case .spendingLimitReached:
        String(localized: "You can change the limit in PhoneIO Helper on your Mac.")
    }
  }
}

extension CallFailure {
  /// What to tell the person when the helper ends a call they were on; `nil` when the call had
  /// simply done its job.
  init?(_ cancellation: CallCancellation) {
    switch cancellation {
      case .busy: self = .busy
      case .voiceUnavailable: self = .voiceUnavailable
      case .spendingLimitReached: self = .spendingLimitReached
      case .voiceEnded, .phoneUnreachable: self = .connectionLost
      case .returnedToMac, .noLongerNeeded, .unanswered, .instructionSent, .answeredElsewhere,
        .declinedElsewhere:
        return nil
    }
  }
}
