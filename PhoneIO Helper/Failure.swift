import Foundation

/// Something that went wrong, worded for an alert.
struct Failure: Equatable {
  /// What could not be done.
  let title: String

  /// Why, and what to do about it.
  let detail: String

  /// The most telling line of the two.
  var reason: String { detail.isEmpty ? title : detail }

  init(title: String, detail: String) {
    self.title = title
    self.detail = detail
  }

  init(savingSettings error: any Error) {
    self.init(
      title: String(localized: "Couldn’t save your settings."),
      detail: error.localizedDescription
    )
  }

  init(_ error: any Error) {
    guard let error = error as? any LocalizedError, let title = error.errorDescription else {
      self.init(
        title: String(localized: "Something went wrong."),
        detail: error.localizedDescription
      )
      return
    }
    self.init(
      title: title,
      detail: [error.failureReason, error.recoverySuggestion].compactMap(\.self)
        .joined(separator: " ")
    )
  }
}
