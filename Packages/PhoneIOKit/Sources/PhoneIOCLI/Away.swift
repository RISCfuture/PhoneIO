import ArgumentParser
import Foundation
import PhoneIOCore
import PhoneIOHelperKit

struct Away: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract:
      "Shows whether the helper thinks you’re at the Mac, and why the phone would or wouldn’t ring."
  )

  func run() async throws {
    let status = try await HelperClient().awayStatus()
    status.presence.sentences.forEach { print($0) }
    if status.isLeaving { print(String(localized: "You said you were leaving.")) }
    for (session, outlook) in status.outlooks.sorted(by: { $0.key.description < $1.key.description }
    ) {
      print("\(session): \(outlook.sentence)")
    }
  }
}

extension Presence {
  fileprivate var sentences: [String] {
    [
      isScreenLocked
        ? String(localized: "The screen is locked.") : String(localized: "The screen is unlocked."),
      isDisplayAsleep ? String(localized: "The display is asleep.") : nil,
      String(
        localized:
          "The last input was \(idle.formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))) ago."
      ),
      isMicrophoneInUse
        ? String(localized: "The microphone is in use, so the phone won’t ring.") : nil
    ]
    .compactMap(\.self)
  }
}

extension RingOutlook {
  fileprivate var sentence: String {
    switch self {
      case .ringing: String(localized: "about to ring the phone")
      case .waitingForAbsence: String(localized: "waiting until you’ve been away long enough")
      case .heldByMicrophone: String(localized: "not ringing while the microphone is in use")
      case .heldByQuietHours: String(localized: "not ringing during quiet hours")
      case .heldByDoNotDisturb:
        String(localized: "not ringing or notifying: Do Not Disturb is on")
      case .heldByMissingPhone: String(localized: "not ringing: no phone is paired")
      case .heldByCall: String(localized: "waiting for the current call to end")
      case .heldBySpendingLimit:
        String(localized: "not ringing: today’s calls have reached the spending limit")
      case .nothingAsked: String(localized: "finished without asking for anything")
      case .alreadyRung: String(localized: "already rang for this turn")
      case .notified(let reason): reason.sentence
    }
  }
}

extension NotificationReason {
  fileprivate var sentence: String {
    switch self {
      case .finished: String(localized: "notified the phone: finished without asking for anything")
      case .quietHours: String(localized: "notified the phone instead of ringing: quiet hours")
      case .microphoneInUse:
        String(localized: "notified the phone instead of ringing: the microphone is in use")
      case .spendingLimitReached:
        String(localized: "notified the phone instead of ringing: the spending limit is reached")
      case .missedCall: String(localized: "notified the phone: the call wasn’t answered")
    }
  }
}
