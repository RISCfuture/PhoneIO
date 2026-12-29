import SwiftUI

/// Settings ▸ Calls: what a call may do, what calls may cost and how the Mac places them.
struct CallsView: View {
  let model: PreferencesModel
  let setup: SetupModel

  var body: some View {
    Form {
      DuringCallsSection(model: model)
      RingMethodSection(model: model, setup: setup)
    }
    .settingsPane()
  }
}

#Preview {
  CallsView(
    model: PreviewHelper.preferencesModel(PreviewHelper.settings),
    setup: PreviewHelper.setupModel()
  )
}
