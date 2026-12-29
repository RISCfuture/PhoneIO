import AVFoundation
import PhoneIOCore
import SwiftUI

/// Scans the pairing code the Mac shows, asking for the camera first if need be.
struct PairingScanner: View {
  /// Called with the pairing link in the code, just before the scanner closes.
  let onScan: (URL) -> Void

  @Environment(\.dismiss)
  private var dismiss
  @State private var access = CameraAccess.current
  @State private var sawOtherCode = false

  var body: some View {
    NavigationStack {
      ScannerContent(access: access, sawOtherCode: sawOtherCode, onCode: read) {
        access = .denied
      }
      .navigationTitle("Scan Pairing Code")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel", role: .cancel) { dismiss() }
        }
      }
    }
    .task { access = await CameraAccess.request() }
  }

  /// Hands on a pairing link and closes; any other code leaves the scanner looking.
  private func read(_ code: String) {
    guard let link = URL(string: code), (try? PairingInvitation(url: link)) != nil else {
      sawOtherCode = true
      return
    }
    onScan(link)
    dismiss()
  }
}

private struct ScannerContent: View {
  let access: CameraAccess
  let sawOtherCode: Bool
  let onCode: (String) -> Void
  let onUnavailable: () -> Void

  var body: some View {
    switch access {
      case .undecided:
        ProgressView()
      case .granted:
        CodeScanner(onCode: onCode, onUnavailable: onUnavailable)
          .ignoresSafeArea(edges: .bottom)
          .accessibilityLabel("Camera")
          .overlay(alignment: .bottom) { ScannerHint(sawOtherCode: sawOtherCode) }
      case .denied:
        CameraDeniedView()
    }
  }
}

private struct ScannerHint: View {
  let sawOtherCode: Bool

  var body: some View {
    Group {
      if sawOtherCode {
        Text("That isn’t a PhoneIO pairing code. Show the code in PhoneIO Helper on your Mac.")
      } else {
        Text("Point the camera at the code on your Mac.")
      }
    }
    .multilineTextAlignment(.center)
    .padding()
    .glassEffect(in: .rect(cornerRadius: 26))
    .padding()
  }
}

private struct CameraDeniedView: View {
  @Environment(\.openURL)
  private var openURL

  var body: some View {
    ContentUnavailableView {
      Label("PhoneIO Can’t Use the Camera", systemImage: "camera")
    } description: {
      Text(
        """
        Allow the camera in Settings to scan the pairing code here, or scan it with the Camera app \
        instead.
        """
      )
    } actions: {
      Button("Open Settings") {
        URL(string: UIApplication.openSettingsURLString).map { openURL($0) }
      }
      .buttonStyle(.bordered)
      .controlSize(.large)
      .accessibilityIdentifier("open-settings")
    }
  }
}

/// Whether the person lets the app use the camera.
private enum CameraAccess {
  case undecided
  case granted
  case denied

  static var current: Self {
    switch AVCaptureDevice.authorizationStatus(for: .video) {
      case .authorized: .granted
      case .notDetermined: .undecided
      default: .denied
    }
  }

  /// Asks for the camera, unless the person has already answered.
  static func request() async -> Self {
    await AVCaptureDevice.requestAccess(for: .video) ? .granted : .denied
  }
}

#Preview("Looking") {
  ScannerHint(sawOtherCode: false)
}

#Preview("Another code") {
  ScannerHint(sawOtherCode: true)
}

#Preview("Camera denied") {
  CameraDeniedView()
}
