import SwiftUI

extension View {
  /// Makes a button the screen’s one primary action: prominent glass in the other time of day’s
  /// color, the night with a green label in the light appearance and green with a night label in
  /// the dark.
  ///
  /// Use it on at most one button per screen.
  func signalProminent() -> some View {
    buttonStyle(SignalButtonStyle())
  }
}

private struct SignalButtonStyle: PrimitiveButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    Button(role: configuration.role, action: configuration.trigger) {
      SignalLabel(label: configuration.label)
    }
    .buttonStyle(.glassProminent)
    .tint(Color(.action))
  }
}

/// The label in the color that reads on the fill, and left to the system’s dimming on a disabled
/// button.
private struct SignalLabel: View {
  let label: PrimitiveButtonStyleConfiguration.Label

  @Environment(\.isEnabled)
  private var isEnabled

  var body: some View {
    label.foregroundStyle(isEnabled ? AnyShapeStyle(Color(.onAction)) : AnyShapeStyle(.secondary))
  }
}

private struct SignalButtonSample: View {
  var body: some View {
    VStack(spacing: Rhythm.pair) {
      Button {
      } label: {
        Label {
          Text(verbatim: "Call")
        } icon: {
          Image(systemName: "phone.fill")
        }
        .frame(maxWidth: .infinity)
      }
      .signalProminent()
      Button {
      } label: {
        Text(verbatim: "Send").frame(maxWidth: .infinity)
      }
      .signalProminent()
      .disabled(true)
    }
    .controlSize(.large)
    .padding(Rhythm.inset)
  }
}

#Preview("Light") {
  SignalButtonSample()
}

#Preview("Dark") {
  SignalButtonSample()
    .preferredColorScheme(.dark)
}
