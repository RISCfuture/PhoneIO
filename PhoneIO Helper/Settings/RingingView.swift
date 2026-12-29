import SwiftUI

/// Settings ▸ Ringing: when the phone rings, and when it never does.
struct RingingView: View {
  let model: PreferencesModel

  var body: some View {
    Form {
      RingingSection(model: model)
      QuietHoursSection(model: model)
    }
    .settingsPane()
  }
}

#Preview {
  RingingView(model: PreviewHelper.preferencesModel(PreviewHelper.settings))
}
