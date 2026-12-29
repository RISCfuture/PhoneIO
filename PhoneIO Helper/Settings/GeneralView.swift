import SwiftUI

/// Settings ▸ General: how the app starts, its command-line tool and crash reports.
struct GeneralView: View {
  let loginItem: any LoginItemRegistering
  let commandLineTool: CommandLineToolModel

  var body: some View {
    Form {
      LaunchAtLoginSection(loginItem: loginItem)
      CommandLineToolSection(model: commandLineTool)
      CrashReportsSection()
    }
    .settingsPane()
  }
}

private struct CrashReportsSection: View {
  @AppStorage(CrashReporting.consentKey)
  private var isSending = false

  private var sendsReports: Binding<Bool> {
    Binding {
      isSending
    } set: { sends in
      CrashReporting.setSending(sends)
    }
  }

  var body: some View {
    Section {
      Toggle("Send crash reports", isOn: sendsReports)
        .disabled(!CrashReporting.isAvailable)
        .accessibilityIdentifier("crashReportsToggle")
    } footer: {
      Text(
        "A report holds crash and diagnostic data and a random identifier for this installation. It never holds what a session or a call said, file paths or keys."
      )
    }
  }
}

#Preview {
  GeneralView(
    loginItem: StubLoginItem(),
    commandLineTool: CommandLineToolModel(defaultFolder: .temporaryDirectory)
  )
}
