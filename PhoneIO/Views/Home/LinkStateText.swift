import SwiftUI

/// The state of the connection to the Mac, in words.
struct LinkStateText: View {
  let state: HelperLink.State

  var body: some View {
    switch state {
      case .connected: Text("Connected")
      case .connecting: Text("Connecting…")
      case .disconnected: Text("Not reachable")
    }
  }
}

extension HelperLink.State {
  /// The state of the connection as a sentence that names the Mac.
  func summary(mac name: String) -> String {
    switch self {
      case .connected: String(localized: "Connected to \(name)")
      case .connecting: String(localized: "Connecting to \(name)…")
      case .disconnected: String(localized: "\(name) is not reachable")
    }
  }
}
