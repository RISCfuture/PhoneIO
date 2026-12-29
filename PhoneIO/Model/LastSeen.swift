import Foundation

/// When the Mac was last heard from, in words that name the day once it is no longer today.
struct LastSeen {
  let date: Date

  /// The heading over sessions that are out of date.
  var heading: String {
    isToday
      ? String(localized: "Last Seen at \(date, format: .dateTime.hour().minute())")
      : String(localized: "Last Seen \(dayAndTime)")
  }

  /// The time alone, with the day unless that is today.
  var time: String {
    isToday ? date.formatted(date: .omitted, time: .shortened) : dayAndTime
  }

  private var isToday: Bool { Calendar.current.isDateInToday(date) }

  private var dayAndTime: String { date.formatted(date: .abbreviated, time: .shortened) }
}
