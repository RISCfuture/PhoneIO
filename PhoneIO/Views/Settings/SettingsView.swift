import PhoneIOCore
import SwiftUI

/// The paired Mac and crash reports, with the way to what the app is.
struct SettingsView: View {
  @Environment(AppModel.self)
  private var model
  @Environment(\.dismiss)
  private var dismiss

  var body: some View {
    NavigationStack {
      Form {
        if let pairing = model.pairing {
          PairedMacSection(
            pairing: pairing,
            state: model.link.state,
            route: model.link.route,
            unpair: model.unpair
          )
        }
        CrashReportsSection(isAvailable: CrashReporting.isAvailable)
        Section {
          NavigationLink("About PhoneIO") { AboutView() }
            .accessibilityIdentifier("about")
        }
      }
      .navigationTitle("Settings")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .close) { dismiss() }
            .accessibilityIdentifier("close-settings")
        }
      }
    }
  }
}

extension LinkRoute {
  fileprivate var name: String {
    switch self {
      case .direct: String(localized: "Direct")
      case .relay: String(localized: "Through the relay, encrypted")
    }
  }
}

private struct PairedMacSection: View {
  let pairing: PairingInvitation
  let state: HelperLink.State

  /// How the Mac is reached; `nil` unless it is connected.
  let route: LinkRoute?

  let unpair: () -> Void

  @State private var isConfirming = false

  var body: some View {
    Section {
      LabeledContent("Name", value: pairing.displayName)
      if let address = pairing.address {
        LabeledContent("Address") {
          Text(address)
            .monospaced()
            .textSelection(.enabled)
        }
      }
      LabeledContent("Status") { LinkStateText(state: state) }
      if let route { LabeledContent("Connection", value: route.name) }
      Button("Unpair This Mac…", role: .destructive) { isConfirming = true }
        .accessibilityIdentifier("unpair")
        .confirmationDialog(
          "Unpair \(pairing.displayName)?",
          isPresented: $isConfirming,
          titleVisibility: .visible
        ) {
          Button("Unpair", role: .destructive, action: unpair)
            .accessibilityIdentifier("confirm-unpair")
        } message: {
          Text(
            """
            This iPhone stops ringing for your Mac’s sessions. To pair again, scan a new code from \
            PhoneIO Helper.
            """
          )
        }
    } header: {
      Text("Paired Mac")
    }
  }
}

private struct CrashReportsSection: View {
  @AppStorage(CrashReporting.consentKey)
  private var hasConsented = false

  let isAvailable: Bool

  private var sendsReports: Binding<Bool> {
    Binding {
      isAvailable && hasConsented
    } set: { sends in
      CrashReporting.setSending(sends)
    }
  }

  var body: some View {
    Section {
      Toggle("Send Crash Reports", isOn: sendsReports)
        .disabled(!isAvailable)
        .accessibilityIdentifier("send-crash-reports")
    } footer: {
      if isAvailable {
        Text(
          """
          A report holds crash and diagnostic data and a random identifier for this installation. \
          It doesn’t hold what was said on a call, session content or keys, and the file paths it \
          recognizes are removed.
          """
        )
      } else {
        Text("This version of PhoneIO can’t send crash reports.")
      }
    }
  }
}

#Preview {
  SettingsView()
    .environment(PreviewHelper.model())
}

#Preview("Crash reports, in a build that sends them") {
  Form { CrashReportsSection(isAvailable: true) }
}
