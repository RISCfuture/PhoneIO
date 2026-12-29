import PhoneIOHelperKit
import SwiftUI

/// How long the person must have been away before the phone rings.
struct RingingSection: View {
  private static let lockedWaits = [0, 30, 60, 90, 120, 300, 600, 900, 1800, 3600]
  private static let unlockedWaits = [30, 60, 120, 300, 600, 900, 1800, 3600]
  private static let leavingWaits = [AwayPolicy.atMacSeconds, 20, 30, 60, 120, 300]
  private static let warnings = [0, 5, 10, 20, 30, 60, 120, 300]

  let model: PreferencesModel

  var body: some View {
    Section {
      WaitPicker(
        title: "After a session finishes",
        choices: Self.lockedWaits,
        seconds: model.binding(\.away.lockedWaitSeconds)
      )
      .accessibilityIdentifier("lockedWaitStepper")
      WaitPicker(
        title: "After you last used the Mac",
        choices: Self.lockedWaits,
        seconds: model.binding(\.away.lockedIdleSeconds)
      )
      .accessibilityIdentifier("lockedIdleStepper")
    } header: {
      Text("Ring when the screen is locked")
    } footer: {
      Text("Your iPhone rings once both times have passed.")
    }
    Section {
      WaitPicker(
        title: "After you last used the Mac",
        choices: Self.unlockedWaits,
        seconds: model.binding(\.away.unlockedIdleSeconds)
      )
      .accessibilityIdentifier("unlockedIdleStepper")
      WaitPicker(
        title: "After you choose I’m Leaving",
        choices: Self.leavingWaits,
        seconds: model.binding(\.away.leavingIdleSeconds)
      )
      .accessibilityIdentifier("leavingIdleStepper")
      WaitPicker(
        title: "Warn on this Mac first for",
        choices: Self.warnings,
        seconds: model.binding(\.away.warningSeconds)
      )
      .accessibilityIdentifier("warningStepper")
    } header: {
      Text("Ring when the screen is unlocked")
    } footer: {
      Text("Using the Mac during the warning calls off the ring.")
    }
    Section {
      Toggle(
        "Notify my iPhone when a session finishes and asks nothing",
        isOn: model.binding(\.away.notifiesOfFinishedWork)
      )
      .accessibilityIdentifier("finishedWorkToggle")
    }
  }
}

#Preview {
  Form { RingingSection(model: PreviewHelper.preferencesModel()) }
    .settingsPane()
}
