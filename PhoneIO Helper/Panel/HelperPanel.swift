import PhoneIOHelperKit
import SwiftUI

/// The panel under the helper's menu bar item.
struct HelperPanel: View {
  private static let width: CGFloat = 320

  /// The tallest the panel's sections may be before they scroll.
  private static let heightLimit: CGFloat = 640

  let model: HelperModel

  @Environment(\.appearsActive)
  private var appearsActive

  var body: some View {
    VStack(spacing: 0) {
      CappedHeight(limit: Self.heightLimit) {
        Form {
          StatusSection(model: model)
          SessionSections(model: model)
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
      }
      CallBar(model: model)
        .padding([.horizontal, .bottom], Rhythm.margin)
    }
    .frame(width: Self.width)
    .onAppear { model.panelOpened() }
    .onChange(of: appearsActive) { if appearsActive { model.panelOpened() } }
  }
}

#Preview("Sessions") {
  HelperPanel(model: PreviewHelper.helperModel())
}

#Preview("No sessions") {
  HelperPanel(model: PreviewHelper.helperModel(sessions: []))
}

#Preview("Unfinished setup") {
  HelperPanel(model: PreviewHelper.helperModel(finished: [.agents]))
}

#Preview("Unregistered phone") {
  HelperPanel(
    model: PreviewHelper.helperModel(
      finished: Set(SetupStep.allCases),
      awaitsPhoneRegistration: true
    )
  )
}
