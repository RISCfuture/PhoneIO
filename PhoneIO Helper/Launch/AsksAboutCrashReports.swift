import SwiftUI

/// Asks, the first time a reporting build opens a window, whether to send crash reports.
///
/// Every window that can open first carries it, and the first to appear asks; the others stay
/// quiet. A window that closes unanswered leaves the question for the next launch.
struct AsksAboutCrashReports: ViewModifier {
  private static var isAsked = false

  @State private var isAsking = false

  func body(content: Content) -> some View {
    content
      .task { claimQuestion() }
      .onDisappear { releaseQuestion() }
      .alert("Send crash reports?", isPresented: $isAsking) {
        Button("Send Crash Reports") { CrashReporting.setSending(true) }
        Button("Don’t Send", role: .cancel) { CrashReporting.setSending(false) }
      } message: {
        Text(
          """
          If PhoneIO Helper crashes, it can send a report to help fix the bug. A report holds \
          crash and diagnostic data and a random identifier for this installation. It doesn’t hold \
          what a session or a call said, or keys, and the file paths it recognizes are removed. \
          You can change this at any time in Settings ▸ General.
          """
        )
      }
  }

  private func claimQuestion() {
    guard CrashReporting.needsConsent, !Self.isAsked else { return }
    Self.isAsked = true
    isAsking = true
  }

  private func releaseQuestion() {
    if isAsking { Self.isAsked = false }
  }
}
