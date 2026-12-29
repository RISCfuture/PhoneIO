public import Foundation

/// Keeps each day's use of the paid services, so that calls can be held to the daily limit.
public actor SpendingLedger {
  private static let daysKept = 60

  private let file: URL
  private var loaded: [String: CallRecord.Usage]?

  private var days: [String: CallRecord.Usage] {
    if let loaded { return loaded }
    let days =
      (try? Data(contentsOf: file)).flatMap {
        try? JSONDecoder().decode([String: CallRecord.Usage].self, from: $0)
      } ?? [:]
    loaded = days
    return days
  }

  /// Creates a ledger kept in the helper's folder.
  public init(paths: HelperPaths = .standard) {
    file = paths.spending
  }

  /// The calendar day `date` falls on where the Mac is, so that the limit starts over at midnight
  /// there.
  private static func day(of date: Date) -> String {
    date.formatted(
      Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.dash)
    )
  }

  /// What calls have used on the given day.
  public func usage(on date: Date = .now) -> CallRecord.Usage {
    days[Self.day(of: date), default: .init()]
  }

  /// Adds a finished call's use to its day.
  func record(_ usage: CallRecord.Usage, on date: Date = .now) {
    var days = days
    days[Self.day(of: date), default: .init()] += usage
    for day in days.keys.sorted().dropLast(Self.daysKept) { days[day] = nil }
    loaded = days
    try? JSONEncoder().encode(days).write(to: file, options: .atomic)
  }
}

/// What calls have used and cost today, against the daily limit.
public struct SpendingSummary: Codable, Sendable, Equatable {
  public let usage: CallRecord.Usage
  public let estimatedCostUSD: Double
  public let dailyLimitUSD: Double

  /// Whether another call may be placed today.
  public var allowsCalls: Bool { estimatedCostUSD < dailyLimitUSD }
}

extension SpendingSummary {
  /// A summary of what calls cost that leaves out what they used, for tests and previews.
  public init(estimatedCostUSD: Double, dailyLimitUSD: Double) {
    self.init(usage: .init(), estimatedCostUSD: estimatedCostUSD, dailyLimitUSD: dailyLimitUSD)
  }
}

extension CallRecord.Usage {
  static func += (lhs: inout Self, rhs: Self) {
    lhs.voiceSeconds += rhs.voiceSeconds
    lhs.backend += rhs.backend
  }
}
