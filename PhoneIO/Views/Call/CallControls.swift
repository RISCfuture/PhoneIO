import PhoneIOCore
import SwiftUI

/// The round buttons that mute the call, move it to the speaker and end it. Only ending it can be
/// done while it connects.
struct CallControls: View {
  let call: OngoingCall
  let calls: CallController

  private var isConnecting: Bool { call.phase == .connecting }

  var body: some View {
    HStack(alignment: .top) {
      CallToggle(title: "Mute", systemImage: "mic.slash.fill", isOn: call.isMuted) {
        Task { await calls.toggleMute() }
      }
      .disabled(isConnecting)
      .accessibilityIdentifier("mute")
      if call.offersSpeaker {
        CallToggle(
          title: "Speaker",
          systemImage: "speaker.wave.3.fill",
          isOn: call.isOnSpeaker,
          toggle: calls.toggleSpeaker
        )
        .disabled(isConnecting)
        .accessibilityIdentifier("speaker")
      }
      Button("End", systemImage: "phone.down.fill", role: .destructive) {
        Task { await calls.hangUp() }
      }
      .buttonStyle(CallControlStyle(fill: .red, symbolColor: .white))
      .accessibilityLabel("End call")
      .accessibilityIdentifier("hang-up")
    }
  }
}

/// A round button that lights up while what it controls is on.
private struct CallToggle: View {
  let title: LocalizedStringKey
  let systemImage: String
  let isOn: Bool
  let toggle: () -> Void

  var body: some View {
    Button(title, systemImage: systemImage, action: toggle)
      .buttonStyle(
        isOn
          ? CallControlStyle(fill: .primary, symbolColor: Color(.night))
          : CallControlStyle(fill: nil, symbolColor: .primary)
      )
      .accessibilityAddTraits(.isToggle)
      .accessibilityValue(isOn ? Text("On") : Text("Off"))
  }
}

/// A round button with its title underneath, as in the Phone app.
private struct CallControlStyle: ButtonStyle {
  /// What fills the circle; `nil` leaves it clear.
  let fill: Color?
  let symbolColor: Color

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .labelStyle(CallControlLabelStyle(fill: fill, symbolColor: symbolColor))
      .frame(maxWidth: .infinity)
  }
}

private struct CallControlLabelStyle: LabelStyle {
  private static let largestDiameter: CGFloat = 96

  let fill: Color?
  let symbolColor: Color

  @Environment(\.isEnabled)
  private var isEnabled
  @ScaledMetric(relativeTo: .title)
  private var diameter: CGFloat = 72

  func makeBody(configuration: Configuration) -> some View {
    VStack(spacing: Rhythm.pair) {
      configuration.icon
        .font(.title)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .foregroundStyle(symbolColor)
        .frame(
          width: min(diameter, Self.largestDiameter),
          height: min(diameter, Self.largestDiameter)
        )
        .glassEffect(.regular.tint(fill).interactive(), in: .circle)
      configuration.title
        .font(.footnote)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .foregroundStyle(Color.primary)
    }
    .opacity(isEnabled ? 1 : 0.4)
  }
}

#Preview("Controls") {
  CallControlsPreview(call: PreviewHelper.call())
}

#Preview("Connecting") {
  CallControlsPreview(call: OngoingCall(id: CallID(), phase: .connecting))
}

#Preview("Muted, on speaker") {
  var call = PreviewHelper.call()
  call.isMuted = true
  call.isOnSpeaker = true
  return CallControlsPreview(call: call)
}

private struct CallControlsPreview: View {
  let call: OngoingCall
  var calls = PreviewHelper.model().calls

  var body: some View {
    CallControls(call: call, calls: calls)
      .preferredColorScheme(.dark)
  }
}
