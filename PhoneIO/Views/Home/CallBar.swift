import PhoneIOCore
import SwiftUI

extension View {
  /// Puts the call button under the view’s scrolling content, which fades out beneath it. A note
  /// above the button needs a solid backdrop to be read, so the content then stops at a hard edge.
  func callBar(title: LocalizedStringKey, subject: SessionKey? = nil) -> some View {
    modifier(CallBarPlacement(title: title, subject: subject))
  }
}

private struct CallBarPlacement: ViewModifier {
  let title: LocalizedStringKey
  let subject: SessionKey?

  @Environment(AppModel.self)
  private var model

  func body(content: Content) -> some View {
    content
      .scrollEdgeEffectStyle(model.hasCallNote(about: subject) ? .hard : .soft, for: .bottom)
      .safeAreaBar(edge: .bottom) { CallBar(title: title, subject: subject) }
  }
}

extension AppModel {
  fileprivate var canCall: Bool { link.state == .connected }

  /// Whether the call button has something to say above it.
  fileprivate func hasCallNote(about key: SessionKey?) -> Bool { !canCall || isStopped(key) }

  /// Whether the session is one that takes no instruction from a call.
  fileprivate func isStopped(_ key: SessionKey?) -> Bool {
    sessions[key: key]?.status == .interrupted
  }
}

/// The button that calls the agent, within reach of the thumb, with why it can’t when it can’t, and
/// what a call can’t do for a stopped session.
struct CallBar: View {
  let title: LocalizedStringKey
  var subject: SessionKey?

  @Environment(AppModel.self)
  private var model

  var body: some View {
    VStack(spacing: Rhythm.pair) {
      if model.isStopped(subject) {
        CallNote(words: "You can talk about this session, but a call can’t send it instructions.")
          .accessibilityIdentifier("call-limit")
      }
      if !model.canCall {
        CallNote(words: "You can call once your Mac is connected.")
          .accessibilityIdentifier("call-unavailable")
      }
      CallButton(title: title, isSecondary: model.isStopped(subject)) {
        model.callAgent(about: subject)
      }
      .controlSize(.large)
      .disabled(!model.canCall)
      .accessibilityIdentifier("call-agent")
    }
    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    .padding(.horizontal)
    .padding(.vertical, Rhythm.pair)
    // A hard scroll edge still lets the list show through, which a note can’t be read against.
    .background(
      model.hasCallNote(about: subject) ? Color(.systemGroupedBackground) : .clear
    )
  }
}

/// A line above the call button.
private struct CallNote: View {
  let words: LocalizedStringKey

  var body: some View {
    Text(words)
      .font(.footnote)
      .foregroundStyle(.secondary)
      .multilineTextAlignment(.center)
  }
}

/// The screen’s primary button, or a bordered one when a call can do less than usual.
private struct CallButton: View {
  let title: LocalizedStringKey
  let isSecondary: Bool
  let call: () -> Void

  var body: some View {
    if isSecondary {
      Button(action: call) { CallLabel(title: title) }
        .buttonStyle(.bordered)
    } else {
      Button(action: call) { CallLabel(title: title) }
        .signalProminent()
    }
  }
}

private struct CallLabel: View {
  let title: LocalizedStringKey

  var body: some View {
    Label(title, systemImage: "phone.fill")
      .frame(maxWidth: .infinity)
  }
}

#Preview("Connected") {
  CallBar(title: "Call the Agent")
    .environment(PreviewHelper.model())
}

#Preview("Not connected") {
  CallBar(title: "Call the Agent")
    .environment(PreviewHelper.model(mac: .unreachable))
}

#Preview("Stopped session") {
  CallBar(title: "Call About This", subject: SampleData.interrupted.key)
    .environment(PreviewHelper.model())
}
