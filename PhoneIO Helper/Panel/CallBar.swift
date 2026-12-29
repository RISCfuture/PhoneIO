import AppKit
import GitHubUpdateChecker
import PhoneIOHelperKit
import SwiftUI

/// The bottom of the panel: the command that rings the phone now and, under it, what calls have
/// cost today beside the menu of everything else.
struct CallBar: View {
  let model: HelperModel

  var body: some View {
    VStack(spacing: Rhythm.part) {
      Button {
        model.callPhone()
      } label: {
        Text("Call Me Now")
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.large)
      .disabled(!model.canCall || model.waitingSessions.isEmpty)
      .accessibilityIdentifier("callNowButton")
      HStack(spacing: Rhythm.part) {
        if let spending = model.overview.spending {
          SpendingMeter(spending: spending)
        } else {
          Spacer()
        }
        PanelMenu(updates: model.updates)
      }
    }
  }
}

/// What calls have cost today, against the day's limit.
private struct SpendingMeter: View {
  let spending: SpendingSummary

  var body: some View {
    ProgressView(value: spending.fractionSpent) {
      Text(spending.statement)
        .monospaced()
    }
  }
}

/// The commands that open a window or end the helper, under a gear.
private struct PanelMenu: View {
  let updates: GitHubUpdates

  private let windows = WindowOpener()

  var body: some View {
    Menu {
      Section {
        Button("Settings…") { windows.openSettings() }
          .keyboardShortcut(",")
          .accessibilityIdentifier("settingsMenuItem")
        Button("Set Up PhoneIO…") { windows.open(.setup) }
          .accessibilityIdentifier("setUpMenuItem")
        Button("Check for Updates…") {
          Task { await updates.checkForUpdatesAndShowUI() }
        }
        .disabled(!updates.checker.canCheckForUpdates)
        .accessibilityIdentifier("checkForUpdatesMenuItem")
      }
      Section {
        Button("About PhoneIO Helper") { windows.open(.about) }
          .accessibilityIdentifier("aboutMenuItem")
        Button("PhoneIO Helper Help") {
          NSApplication.shared.activate()
          NSApplication.shared.showHelp(nil)
        }
        .accessibilityIdentifier("helpMenuItem")
      }
      Section {
        Button("Quit PhoneIO Helper") {
          NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
        .accessibilityIdentifier("quitMenuItem")
      }
    } label: {
      Label("PhoneIO Helper Menu", systemImage: "gearshape")
    }
    .labelStyle(.iconOnly)
    .menuStyle(.button)
    .buttonStyle(.borderless)
    .tint(.secondary)
    .fixedSize()
    .accessibilityIdentifier("panelMenu")
  }
}

#Preview("Sessions waiting") {
  CallBar(model: PreviewHelper.helperModel())
    .padding(Rhythm.margin)
}
