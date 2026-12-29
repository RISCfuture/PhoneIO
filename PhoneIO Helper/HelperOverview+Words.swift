import Foundation
import PhoneIOHelperKit

extension HelperOverview {
  /// The one line under the helper’s name: the call going on, else what is wrong, else whether the
  /// phone will ring.
  var statusLine: LocalizedStringResource? {
    call?.title ?? trouble?.statement ?? forecast?.statement
  }
}

extension HelperOverview.LiveCall {
  /// The line that reports the call.
  var title: LocalizedStringResource {
    switch self {
      case .ringing: "Calling Your iPhone"
      case .underWay: "On a Call"
    }
  }
}

extension HelperTrouble {
  /// What is wrong or, where the person puts it right on the phone, what to do there.
  var statement: LocalizedStringResource {
    switch self {
      case .helperStopped(let reason): "PhoneIO Helper isn’t running. \(reason)"
      case .stepMissing(let step): step.lack
      case .phoneUnregistered(let name): "Open PhoneIO on “\(name)” to finish setup"
      case .callFailed(let reason): "The last call failed. \(reason)"
      case .spendingLimitReached: "Today’s calls have reached the daily limit"
    }
  }

  /// The command that opens the trouble’s ``destination``; `nil` where it has none.
  var remedy: LocalizedStringResource? {
    switch self {
      case .stepMissing(.agents), .stepMissing(.openAIKey): "Finish Setting Up PhoneIO…"
      case .stepMissing(.phone): "Pair Your iPhone…"
      case .stepMissing(.projects): "Share a Project Folder…"
      case .spendingLimitReached: "Change the Daily Limit…"
      case .helperStopped, .phoneUnregistered, .callFailed: nil
    }
  }
}

extension SetupStep {
  /// What is wrong while the step is not done.
  fileprivate var lack: LocalizedStringResource {
    switch self {
      case .agents: "Claude Code and Codex don’t report to PhoneIO"
      case .openAIKey: "Calls need an OpenAI API key"
      case .phone: "No iPhone is paired"
      case .projects: "No project folder is shared with calls"
    }
  }
}

extension RingForecast {
  /// The line that says whether the phone will ring.
  var statement: LocalizedStringResource {
    switch self {
      case .whenAway(let phone): "Will ring “\(phone)” when you step away"
      case .onLeaving(let phone): "Will ring “\(phone)” as soon as you step away"
      case .doNotDisturb(let phone):
        "Won’t ring or notify “\(phone)” while Do Not Disturb is on"
      case let .quiet(phone, untilHour):
        "Won’t ring “\(phone)” until quiet hours end at \(QuietHours.time(of: untilHour), format: .dateTime.hour())"
      case .microphoneInUse(let phone): "Won’t ring “\(phone)” while the microphone is in use"
    }
  }
}

extension SpendingSummary {
  private static let price = FloatingPointFormatStyle<Double>.Currency(code: "USD")

  /// The line that says what calls have cost today.
  var statement: LocalizedStringResource {
    "\(estimatedCostUSD, format: Self.price) of \(dailyLimitUSD, format: Self.price) spent today"
  }

  /// How much of the day’s limit is spent, from 0 to 1.
  var fractionSpent: Double {
    dailyLimitUSD > 0 ? min(estimatedCostUSD / dailyLimitUSD, 1) : 1
  }
}
