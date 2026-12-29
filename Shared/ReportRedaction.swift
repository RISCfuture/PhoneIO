import Foundation
import Sentry

/// Strips from a crash report what could identify the person, their Mac or their projects.
///
/// A path is taken to run to the end of its line, because a folder name may contain spaces and
/// nothing in the surrounding text says where one stops. A message that mentions a path early
/// therefore loses the rest of its sentence. Issues are grouped by exception type and stack
/// trace, which redaction leaves alone.
nonisolated enum ReportRedaction {
  /// What every redacted run is replaced with.
  static let placeholder = "⟨redacted⟩"

  /// The event with every string that could carry a path or address redacted, and every loaded
  /// image named by its file alone: where an app is installed can name the account it is in. An
  /// event is never discarded: a crash whose message is gone is still the crash.
  static func redacting(_ event: Event) -> Event {
    event.message = event.message.map(redacting)
    event.exceptions = event.exceptions?.map(redacting)
    event.threads?.forEach { nameImagesByFile(in: $0.stacktrace) }
    nameImagesByFile(in: event.stacktrace)
    event.debugMeta?.forEach { $0.codeFile = $0.codeFile.map(fileName) }
    event.breadcrumbs = event.breadcrumbs?.map(redacting)
    event.extra = event.extra?.mapValues(redactedValue)
    event.request = nil
    event.serverName = nil
    return event
  }

  /// The breadcrumb reduced to its category, type and level. The message and data of a
  /// breadcrumb can carry anything a session said.
  static func redacting(_ breadcrumb: Breadcrumb) -> Breadcrumb {
    let reduced = Breadcrumb(level: breadcrumb.level, category: breadcrumb.category)
    reduced.type = breadcrumb.type
    reduced.timestamp = breadcrumb.timestamp
    return reduced
  }

  /// The string with every address and path in it replaced.
  ///
  /// An address is matched before a path, which cannot see one: the path rule skips a slash that
  /// follows a colon, another slash or a word character, which also keeps it out of `and/or`,
  /// `N/A` and `1/2`.
  static func redacted(_ string: String) -> String {
    let address = #/[A-Za-z][A-Za-z0-9+.\-]*://\S*/#
    let email = #/[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}/#
    let path = #/(?<lead>^|[^:/\w~])(?:~?/[^\s/][^\n]*)/#
    return
      string
      .replacing(address, with: placeholder)
      .replacing(email, with: placeholder)
      .replacing(path) { "\($0.lead)\(placeholder)" }
  }

  private static func redacting(_ message: SentryMessage) -> SentryMessage {
    let redacted = SentryMessage(formatted: self.redacted(message.formatted))
    redacted.message = message.message.map(self.redacted)
    redacted.params = message.params?.map(self.redacted)
    return redacted
  }

  private static func redacting(_ exception: Exception) -> Exception {
    exception.value = exception.value.map(redacted)
    nameImagesByFile(in: exception.stacktrace)
    return exception
  }

  private static func nameImagesByFile(in stacktrace: SentryStacktrace?) {
    stacktrace?.frames.forEach { $0.package = $0.package.map(fileName) }
  }

  private static func fileName(_ path: String) -> String {
    URL(filePath: path).lastPathComponent
  }

  private static func redactedValue(_ value: Any) -> Any {
    switch value {
      case let string as String: redacted(string)
      case let values as [String: Any]: values.mapValues(redactedValue)
      case let values as [Any]: values.map(redactedValue)
      default: value
    }
  }
}
