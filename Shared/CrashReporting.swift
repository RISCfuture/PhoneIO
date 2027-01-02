import Foundation
import Sentry

/// Crash reporting for a shipped launch of either app.
///
/// A report is sent for a crash, a hang, or a launch that follows the system ending the app. A
/// call is about somebody's code, so nothing beyond that event itself leaves the device:
/// `sendDefaultPii` stays off, nothing is traced or profiled, launches are not counted, network
/// requests are not recorded, breadcrumbs keep only their category and level, every event string
/// passes through ``ReportRedaction``, and the description of the device is cut down to its model,
/// system version and memory. The only identifier a report carries for the installation is a
/// random one, minted on this device and derived from neither it nor the person.
///
/// Nothing is sent until the person agrees, in the first-launch prompt or in Settings.
nonisolated enum CrashReporting {
  /// The user-defaults key holding the person's answer, which is absent until they are asked.
  static let consentKey = "SendsCrashReports"

  /// The user-defaults key holding the random installation identifier.
  static let installationIdentifierKey = "CrashReportingInstallationID"

  /// The project's Sentry DSN, which is write-only: it authorizes sending an event and nothing
  /// else. While it is empty no build reports, and nobody is asked whether to.
  private static let dsn =
    "https://d2b22af68aaf5d5efe55cd9456d45bb3@o4510156629475328.ingest.us.sentry.io/4512694350315520"

  /// The `component` tag every event carries, which tells the two apps' reports apart.
  private static var component: String {
    #if os(macOS)
      "helper"
    #else
      "phone"
    #endif
  }

  /// Whether this build can report at all. A debug build's hangs come from the debugger, and
  /// previews have no telemetry worth sending.
  static var isAvailable: Bool {
    #if DEBUG
      false
    #else
      !dsn.isEmpty && ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] != "1"
    #endif
  }

  /// Whether the person has yet to say if they want to send crash reports, in a build that could.
  static var needsConsent: Bool {
    isAvailable && consent() == .undecided
  }

  /// The person's recorded answer.
  ///
  /// - Parameter defaults: Where the answer is kept.
  static func consent(in defaults: UserDefaults = .standard) -> Consent {
    switch defaults.object(forKey: consentKey) as? Bool {
      case true: .granted
      case false: .declined
      case nil: .undecided
    }
  }

  /// The identifier that repeated reports from this device are attributed to, minted on first use.
  ///
  /// - Parameter defaults: Where the identifier is kept.
  static func installationIdentifier(in defaults: UserDefaults = .standard) -> String {
    if let stored = defaults.string(forKey: installationIdentifierKey) { return stored }
    let minted = UUID().uuidString
    defaults.set(minted, forKey: installationIdentifierKey)
    return minted
  }

  /// Starts reporting if the person agreed to it, in a build that reports.
  static func start() {
    guard isAvailable, consent() == .granted, !SentrySDK.isEnabled else { return }
    SentrySDK.start { options in configure(options) }
    SentrySDK.configureScope { scope in
      scope.setTag(value: component, key: "component")
      scope.setUser(User(userId: installationIdentifier()))
    }
  }

  /// Records the person's answer, then starts reporting or shuts it down to match.
  ///
  /// - Parameter sends: Whether the person agreed to send crash reports.
  static func setSending(_ sends: Bool) {
    UserDefaults.standard.set(sends, forKey: consentKey)
    if sends {
      start()
    } else if SentrySDK.isEnabled {
      SentrySDK.close()
    }
  }

  private static func configure(_ options: Sentry.Options) {
    options.dsn = dsn
    options.debug = false
    options.sendDefaultPii = false
    options.enableCaptureFailedRequests = false
    options.enableNetworkTracking = false
    options.enableNetworkBreadcrumbs = false
    options.enableAutoPerformanceTracing = false
    options.enableAutoSessionTracking = false
    options.tracesSampleRate = 0
    options.beforeSend = { ReportRedaction.redacting($0) }
    options.beforeBreadcrumb = { ReportRedaction.redacting($0) }
  }
}

extension CrashReporting {
  /// Whether the person has agreed to send crash reports.
  nonisolated enum Consent: Sendable {
    /// They have not been asked.
    case undecided

    /// They chose to send reports.
    case granted

    /// They chose not to.
    case declined
  }
}
