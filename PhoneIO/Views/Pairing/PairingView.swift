import SwiftUI
import VisionKit

/// Welcomes the person and helps them pair the phone with their Mac, on the field: the sky-blue day
/// in the light appearance and the night in the dark.
struct PairingView: View {
  /// Whether this device can scan a code itself; the Simulator has no camera.
  var offersScanner = DataScannerViewController.isSupported

  @Environment(AppModel.self)
  private var model
  @State private var isScanning = false
  @State private var scannedLink: URL?

  var body: some View {
    ScrollView {
      VStack(spacing: Rhythm.group) {
        WelcomeHeader()
        PairingSteps(offersScanner: offersScanner)
        GetHelperLink()
      }
      .padding()
    }
    .defaultScrollAnchor(.center, for: .alignment)
    .scrollBounceBehavior(.basedOnSize)
    .safeAreaBar(edge: .bottom) {
      if offersScanner { ScanButton { isScanning = true } }
    }
    .background(Color(.field))
    .sheet(isPresented: $isScanning, onDismiss: openScannedLink) {
      PairingScanner { scannedLink = $0 }
    }
  }

  /// Opens the link once the scanner is out of the way of the question it raises.
  private func openScannedLink() {
    guard let link = scannedLink else { return }
    scannedLink = nil
    model.open(link)
  }
}

private struct WelcomeHeader: View {
  var body: some View {
    VStack(spacing: Rhythm.part) {
      SignalBadge()
        .padding(.bottom, Rhythm.part)
      Text("Welcome to PhoneIO")
        .font(.largeTitle.bold())
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("welcome-title")
      Text(
        """
        PhoneIO rings you when a Claude Code or Codex session on your Mac is ready for you and \
        you’re away.
        """
      )
      .foregroundStyle(Color(.fieldSoft))
    }
    .multilineTextAlignment(.center)
  }
}

/// The signal mark in the app icon’s colors, with its rings spreading out behind the screen’s
/// content.
private struct SignalBadge: View {
  private static let ringsReach: CGFloat = 420

  @ScaledMetric(relativeTo: .largeTitle)
  private var side: CGFloat = 128

  var body: some View {
    SignalMark(side: side)
      .background {
        SignalRings(innerRadius: side / 2)
          .frame(width: Self.ringsReach * 2, height: Self.ringsReach * 2)
      }
      .dynamicTypeSize(...DynamicTypeSize.accessibility1)
  }
}

/// Rings that spread from the centre and fade as they go, like a phone’s ring carrying. They hold
/// still when the person has asked for less motion.
private struct SignalRings: View {
  private static let count = 4
  private static let travelTime: TimeInterval = 8
  private static let strongestOpacity = 0.45

  /// Where a ring starts out, at the edge of what the rings surround.
  let innerRadius: CGFloat

  @Environment(\.accessibilityReduceMotion)
  private var reduceMotion

  var body: some View {
    TimelineView(.animation(paused: reduceMotion)) { context in
      let elapsed = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
      Canvas { canvas, size in
        for ring in 0..<Self.count {
          draw(ring, at: elapsed, in: &canvas, size: size)
        }
      }
    }
    .allowsHitTesting(false)
  }

  /// How far out a ring is, from 0 at the centre to 1 where it is gone. The rings set out evenly
  /// spaced.
  private static func progress(of ring: Int, at elapsed: TimeInterval) -> Double {
    (elapsed / travelTime + Double(ring) / Double(count)).truncatingRemainder(dividingBy: 1)
  }

  /// A ring fades in as it leaves the centre and out over the rest of its way.
  private static func opacity(at progress: Double) -> Double {
    let fadeIn = min(progress * 10, 1)
    return strongestOpacity * fadeIn * pow(1 - progress, 2)
  }

  private func draw(
    _ ring: Int,
    at elapsed: TimeInterval,
    in canvas: inout GraphicsContext,
    size: CGSize
  ) {
    let progress = Self.progress(of: ring, at: elapsed)
    let outerRadius = min(size.width, size.height) / 2
    let radius = innerRadius + progress * (outerRadius - innerRadius)
    let bounds = CGRect(
      x: size.width / 2 - radius,
      y: size.height / 2 - radius,
      width: radius * 2,
      height: radius * 2
    )
    canvas.stroke(
      Path(ellipseIn: bounds),
      with: .color(Color(.action).opacity(Self.opacity(at: progress))),
      lineWidth: 2 - progress
    )
  }
}

private struct PairingSteps: View {
  private static let cornerRadius: CGFloat = 26

  let offersScanner: Bool

  @Environment(\.displayScale)
  private var displayScale

  private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Self.cornerRadius) }

  var body: some View {
    VStack(alignment: .leading, spacing: Rhythm.part) {
      PairingStep(number: 1, words: "Open PhoneIO Helper on your Mac and show the pairing code.")
      if offersScanner {
        PairingStep(number: 2, words: "Scan the code with this iPhone.")
      } else {
        PairingStep(
          number: 2,
          words: "Scan the code with the Camera app, then tap the link it shows."
        )
        .accessibilityIdentifier("camera-app-instruction")
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(Rhythm.inset)
    .background(Color(.fieldRaised), in: shape)
    .overlay { shape.strokeBorder(.separator, lineWidth: 1 / displayScale) }
  }
}

/// One step, behind its number on a disc of the main action’s color.
private struct PairingStep: View {
  let number: Int
  let words: LocalizedStringKey

  var body: some View {
    Label {
      Text(words)
    } icon: {
      Image(systemName: "\(number).circle.fill")
        .symbolRenderingMode(.palette)
        .foregroundStyle(Color(.onAction), Color(.action))
        .imageScale(.large)
    }
    .labelStyle(.hanging)
  }
}

/// Leads to the Mac app’s download on the web, as a link whose arrow says that it leaves the app.
private struct GetHelperLink: View {
  var body: some View {
    Link(destination: AppLink.helperDownload) {
      Label("Get PhoneIO Helper for Your Mac", systemImage: "arrow.up.right")
        .labelStyle(TrailingIconLabelStyle())
    }
    .accessibilityIdentifier("get-helper")
  }
}

/// The icon after the title, at the title’s size.
private struct TrailingIconLabelStyle: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: Rhythm.line) {
      configuration.title
      configuration.icon
        .imageScale(.small)
    }
  }
}

private struct ScanButton: View {
  let scan: () -> Void

  var body: some View {
    Button {
      scan()
    } label: {
      ScanLabel()
    }
    .controlSize(.large)
    .signalProminent()
    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    .padding(.horizontal)
    .padding(.bottom, Rhythm.pair)
    .accessibilityIdentifier("scan-pairing-code")
  }
}

private struct ScanLabel: View {
  var body: some View {
    Label("Scan Pairing Code", systemImage: "qrcode.viewfinder")
      .frame(maxWidth: .infinity)
  }
}

#Preview("With a camera") {
  PairingView(offersScanner: true)
    .environment(PreviewHelper.model(mac: .unpaired))
}

#Preview("Without a camera") {
  PairingView(offersScanner: false)
    .environment(PreviewHelper.model(mac: .unpaired))
}
