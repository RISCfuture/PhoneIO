import Foundation
import PhoneIOCore
import Sentry

/// Applies ``ReportScrubbing`` to the parts of a Sentry event and breadcrumb.
///
/// Issues are grouped by exception type and stack trace, which redaction leaves alone.
nonisolated enum ReportRedaction {
  /// The event with every string that could carry a path or address redacted, its context reduced
  /// to what diagnoses a crash, and every loaded image named by its file alone: where an app is
  /// installed can name the account it is in. An event is never discarded: a crash whose message
  /// is gone is still the crash.
  static func redacting(_ event: Event) -> Event {
    event.message = event.message.map(redacting)
    event.exceptions = event.exceptions?.map(redacting)
    event.threads?.forEach(redact)
    nameImagesByFile(in: event.stacktrace)
    event.debugMeta?.forEach { $0.codeFile = $0.codeFile.map(fileName) }
    event.breadcrumbs = event.breadcrumbs?.map(redacting)
    event.extra = event.extra?.mapValues(ReportScrubbing.redacted)
    event.context = event.context.map(ReportScrubbing.diagnosticContext)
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

  private static func redacting(_ message: SentryMessage) -> SentryMessage {
    let redacted = SentryMessage(formatted: ReportScrubbing.redacted(message.formatted))
    redacted.message = message.message.map(ReportScrubbing.redacted)
    redacted.params = message.params?.map(ReportScrubbing.redacted)
    return redacted
  }

  private static func redacting(_ exception: Exception) -> Exception {
    exception.value = exception.value.map(ReportScrubbing.redacted)
    exception.mechanism.map(redact)
    nameImagesByFile(in: exception.stacktrace)
    return exception
  }

  private static func redact(_ mechanism: Mechanism) {
    mechanism.desc = mechanism.desc.map(ReportScrubbing.redacted)
    mechanism.data = mechanism.data?.mapValues(ReportScrubbing.redacted)
  }

  private static func redact(_ thread: SentryThread) {
    thread.name = thread.name.map(ReportScrubbing.redacted)
    nameImagesByFile(in: thread.stacktrace)
  }

  private static func nameImagesByFile(in stacktrace: SentryStacktrace?) {
    stacktrace?.frames.forEach { $0.package = $0.package.map(fileName) }
  }

  private static func fileName(_ path: String) -> String {
    URL(filePath: path).lastPathComponent
  }
}
