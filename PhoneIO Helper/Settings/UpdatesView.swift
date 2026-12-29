import GitHubUpdateChecker
import SwiftUI

/// Settings ▸ Updates: how often the app looks for a new release, and what it skips.
struct UpdatesView: View {
  let updates: GitHubUpdates

  var body: some View {
    @Bindable var preferences = updates.checker.preferences
    Form {
      Picker("Check for updates", selection: $preferences.updateCadence) {
        ForEach(UpdateCadence.allCases, id: \.self) { cadence in
          Text(cadence.title).tag(cadence)
        }
      }
      .accessibilityIdentifier("updateCadencePicker")
      Toggle("Include prerelease versions", isOn: $preferences.checkForPrereleases)
        .accessibilityIdentifier("prereleasesToggle")
      LabeledContent("Last checked") {
        LastCheckedLabel(date: updates.checker.lastCheckDate)
        Button("Check Now") { Task { await updates.checkForUpdatesAndShowUI() } }
          .disabled(!updates.checker.canCheckForUpdates)
          .accessibilityIdentifier("checkForUpdatesButton")
      }
      if !preferences.skippedVersions.isEmpty {
        LabeledContent("Skipped versions") {
          Text(preferences.skippedVersions.sorted().map(\.description).formatted(.list(type: .and)))
            .foregroundStyle(.secondary)
          Button("Reset") { preferences.resetSkippedVersions() }
            .accessibilityIdentifier("resetSkippedVersionsButton")
        }
      }
    }
    .settingsPane()
  }
}

/// When the last check ran.
private struct LastCheckedLabel: View {
  let date: Date?

  var body: some View {
    Group {
      if let date {
        Text(date, format: .relative(presentation: .named))
      } else {
        Text("Never")
      }
    }
    .foregroundStyle(.secondary)
  }
}

extension UpdateCadence {
  fileprivate var title: LocalizedStringResource {
    switch self {
      case .hourly: "Hourly"
      case .daily: "Daily"
      case .weekly: "Weekly"
      case .never: "Never"
    }
  }
}

#Preview {
  UpdatesView(updates: GitHubUpdates(isEnabled: false))
}
