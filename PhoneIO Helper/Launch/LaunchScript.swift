import Foundation
import PhoneIOHelperKit

/// What an isolated launch shows in place of the helper's own reports. A normal run scripts nothing.
struct LaunchScript {
  /// An hour within the default quiet hours.
  static let quietHour = 23

  /// An hour outside the default quiet hours.
  static let wakingHour = 10

  /// Where the call stands, if that is scripted.
  let call: CallPhase?

  /// Why the helper does not start, if it is not to.
  let startFailure: HelperServerError?

  private let spentUSD: Double?
  private let hour: Int?

  /// The hour of the day, from 0 to 23.
  var hourOfDay: Int { hour ?? Calendar.current.component(.hour, from: .now) }

  init(
    call: Call? = nil,
    startFailure: HelperServerError? = nil,
    spentUSD: Double? = nil,
    hour: Int? = nil
  ) {
    self.call = call?.phase
    self.startFailure = startFailure
    self.spentUSD = spentUSD
    self.hour = hour
  }

  /// The scripted spending under the limit in force or, when none is scripted, what was reported.
  func spending(against reported: SpendingSummary) -> SpendingSummary {
    guard let spentUSD else { return reported }
    return .init(estimatedCostUSD: spentUSD, dailyLimitUSD: reported.dailyLimitUSD)
  }

  /// Where a scripted call stands.
  enum Call: String {
    case ringing
    case answered
    case failed

    private static var failure: String {
      let failure = Failure(PushError.phoneGone)
      return "\(failure.title) \(failure.detail)"
    }

    fileprivate var phase: CallPhase {
      switch self {
        case .ringing: .ringing(about: nil)
        case .answered: .underWay(about: nil)
        case .failed: .failed(Self.failure)
      }
    }
  }
}
