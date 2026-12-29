import PhoneIOCore
import SwiftUI

/// The whole of an instruction too long for its card, with the button that sends it beneath.
struct DraftReview: View {
  let draft: InstructionDraft
  let destination: String?
  let state: InstructionDelivery.State
  let macName: String

  /// How the phone checks the person before sending, when the instruction calls for that.
  let authenticationMethod: AuthenticationMethod?
  let send: () -> Void

  @Environment(\.dismiss)
  private var dismiss

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: Rhythm.part) {
          if draft.needsTap { RiskLine(risk: draft.risk) }
          InstructionLine(text: draft.text, identifier: "full-draft-text")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .alignsLabelIcons()
        .padding()
      }
      .scrollEdgeEffectStyle(.soft, for: .bottom)
      .safeAreaBar(edge: .bottom) {
        VStack(alignment: .leading, spacing: Rhythm.part) {
          if case .notSent(let failure) = state {
            NotSentLine(failure: failure, macName: macName)
          }
          if state == .sent {
            SentLine(destination: destination)
          } else {
            DraftAction(state: state, macName: macName) {
              SendButton(authenticationMethod: authenticationMethod, send: send)
            }
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .alignsLabelIcons()
        .padding()
      }
      .navigationTitle(DraftTitle.words(for: destination))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(role: .close) { dismiss() }
            .accessibilityIdentifier("close-review")
        }
      }
    }
    .preferredColorScheme(.dark)
    .presentationBackground(Color(.night))
  }
}

#Preview("Long") {
  DraftReview(
    draft: SampleData.longDraft,
    destination: "Website",
    state: .ready,
    macName: "Studio",
    authenticationMethod: nil
  ) {}
}

#Preview("Affects production, not sent") {
  DraftReview(
    draft: SampleData.riskyDraft,
    destination: nil,
    state: .notSent(.unconfirmed),
    macName: "Studio",
    authenticationMethod: .faceID
  ) {}
}
