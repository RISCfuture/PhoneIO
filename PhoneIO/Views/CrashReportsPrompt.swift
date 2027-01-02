import SwiftUI

extension View {
  /// Asks whether to send crash reports when the model says it is time to.
  func asksAboutCrashReports() -> some View {
    modifier(CrashReportsPrompt())
  }
}

private struct CrashReportsPrompt: ViewModifier {
  @Environment(AppModel.self)
  private var model

  func body(content: Content) -> some View {
    @Bindable var model = model
    content.alert("Send Crash Reports?", isPresented: $model.asksAboutCrashReports) {
      Button("Send Crash Reports") { record(true) }
      Button("Don’t Send", role: .cancel) { record(false) }
    } message: {
      Text(
        """
        If PhoneIO crashes or hits an error, it can send a report to help fix the bug. A report \
        holds crash and diagnostic data and a random identifier for this installation, not what \
        was said on a call, session content or keys, and the file paths it recognizes are removed. \
        You can change this any time in PhoneIO’s settings.
        """
      )
    }
  }

  /// Keeps the answer only in a build that acts on it, so that a later build asks for itself.
  private func record(_ sends: Bool) {
    if CrashReporting.isAvailable { CrashReporting.setSending(sends) }
  }
}

#Preview {
  let model = PreviewHelper.model()
  model.asksAboutCrashReports = true
  return Color.clear
    .asksAboutCrashReports()
    .environment(model)
}
