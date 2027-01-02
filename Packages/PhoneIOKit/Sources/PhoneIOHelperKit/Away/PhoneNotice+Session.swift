import Foundation
import PhoneIOCore

extension PhoneNotice {
  init(_ reason: NotificationReason, about session: SessionSummary) {
    let project = URL(filePath: session.workingDirectory).lastPathComponent
    self.init(
      session: session.key,
      title: project,
      body: reason.sentence(about: project),
      offersCallBack: reason.leavesRoomForCall
    )
  }
}

extension NotificationReason {
  /// Whether a call would tell the person something, and could be placed.
  fileprivate var leavesRoomForCall: Bool {
    switch self {
      case .quietHours, .microphoneInUse, .missedCall: true
      case .finished, .spendingLimitReached: false
    }
  }

  fileprivate func sentence(about project: String) -> String {
    switch self {
      case .finished:
        String(localized: "“\(project)” finished and asks nothing.", bundle: .module)
      case .quietHours:
        String(
          localized: "“\(project)” is ready for you. The phone didn’t ring because of quiet hours.",
          bundle: .module
        )
      case .microphoneInUse:
        String(
          localized:
            "“\(project)” is ready for you. The phone didn’t ring because the Mac’s microphone is in use.",
          bundle: .module
        )
      case .spendingLimitReached:
        String(
          localized:
            "“\(project)” is ready for you. The phone didn’t ring because today’s calls have reached the spending limit.",
          bundle: .module
        )
      case .missedCall:
        String(
          localized: "“\(project)” is ready for you. The call wasn’t answered.",
          bundle: .module
        )
    }
  }
}
