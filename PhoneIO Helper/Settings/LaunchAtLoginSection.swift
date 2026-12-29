import AppKit
import ServiceManagement
import SwiftUI

/// Whether the app opens at login, as the system has it.
struct LaunchAtLoginSection: View {
  let loginItem: any LoginItemRegistering

  @State private var status = LoginItemStatus.disabled
  @State private var failure: Failure?

  private var isEnabled: Binding<Bool> {
    Binding {
      status != .disabled
    } set: { isEnabled in
      change(to: isEnabled)
    }
  }

  var body: some View {
    Section {
      Toggle("Launch at login", isOn: isEnabled)
        .accessibilityIdentifier("launchAtLoginToggle")
      if status == .requiresApproval {
        LabeledContent("Allow PhoneIO Helper in System Settings to finish.") {
          Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
            .accessibilityIdentifier("openLoginItemsButton")
        }
      }
    } footer: {
      Text("Your iPhone can ring only while PhoneIO Helper is open.")
    }
    .onAppear { status = loginItem.status }
    .onReceive(
      NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
    ) { _ in
      status = loginItem.status
    }
    .failureAlert($failure)
  }

  private func change(to isEnabled: Bool) {
    do {
      try loginItem.setEnabled(isEnabled)
    } catch {
      failure = Failure(error)
    }
    status = loginItem.status
  }
}

#Preview {
  Form { LaunchAtLoginSection(loginItem: StubLoginItem()) }
    .settingsPane()
}
