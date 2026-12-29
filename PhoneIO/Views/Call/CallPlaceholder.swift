import SwiftUI

/// Fills the call until something is said: it is connecting, or it is listening.
struct CallPlaceholder: View {
  let isConnecting: Bool

  @Environment(\.accessibilityReduceMotion)
  private var reducesMotion
  @ScaledMetric(relativeTo: .largeTitle)
  private var markSize: CGFloat = 72

  /// How strongly the ring shows, moment by moment: it sweeps while the call connects.
  private var ringOpacities: [Double] {
    isConnecting && !reducesMotion ? [0.3, 1] : [1]
  }

  var body: some View {
    VStack(spacing: Rhythm.inset) {
      BrandSymbol.signal.image
        .font(.system(size: markSize))
        .symbolRenderingMode(.palette)
        .phaseAnimator(ringOpacities) { mark, opacity in
          mark.foregroundStyle(.white, Color(.signal).opacity(opacity))
        }
        .accessibilityHidden(true)
      Group {
        if isConnecting {
          Text("Connecting to your Mac…")
        } else {
          Text("Listening…")
        }
      }
      .font(.subheadline)
      .foregroundStyle(.secondary)
      .multilineTextAlignment(.center)
      .accessibilityIdentifier("call-placeholder")
    }
    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    .padding()
  }
}

#Preview("Connecting") {
  CallPlaceholder(isConnecting: true)
}

#Preview("Listening") {
  CallPlaceholder(isConnecting: false)
}
