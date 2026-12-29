import PhoneIOCore
import SwiftUI

/// Shows the instruction exactly as it will be sent and where it goes, with the button that sends
/// it. An instruction too long for the card is read, and sent, in a sheet.
struct DraftCard: View {
  private static let cornerRadius: CGFloat = 26
  private static let previewLines = 4
  private static let sentLines = 2

  let draft: InstructionDraft

  /// The project whose session gets the instruction, when the phone knows it.
  let destination: String?

  /// How far sending the instruction has come.
  let state: InstructionDelivery.State
  let macName: String
  let authenticationMethod: AuthenticationMethod
  let send: () -> Void

  @Environment(\.displayScale)
  private var displayScale
  @Environment(\.dynamicTypeSize)
  private var dynamicTypeSize
  @ScaledMetric private var tallestText: CGFloat = 160
  @State private var textHeight: CGFloat = 0
  @State private var isReviewing = false

  private var fits: Bool { textHeight <= tallestText }

  /// Whether the warning sits right above the button, as it does at the accessibility text sizes,
  /// where the top of the card can be out of view.
  private var warnsByButton: Bool { dynamicTypeSize.isAccessibilitySize }

  /// How the phone checks the person before sending, when the instruction calls for that.
  private var checkedMethod: AuthenticationMethod? {
    draft.needsTap ? authenticationMethod : nil
  }

  private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Self.cornerRadius) }

  var body: some View {
    VStack(alignment: .leading, spacing: Rhythm.part) {
      if state == .sent {
        SentLine(destination: destination)
        InstructionLine(text: draft.text, identifier: "draft-text")
          .foregroundStyle(.secondary)
          .lineLimit(Self.sentLines)
      } else {
        DraftTitle(destination: destination)
        if draft.needsTap, !warnsByButton { RiskLine(risk: draft.risk) }
        InstructionLine(text: draft.text, identifier: "draft-text")
          .lineLimit(fits ? nil : Self.previewLines)
          .background(alignment: .top) { TextMeasure(text: draft.text, height: $textHeight) }
        if case .notSent(let failure) = state {
          NotSentLine(failure: failure, macName: macName)
        }
        if draft.needsTap, warnsByButton { RiskLine(risk: draft.risk) }
        DraftAction(state: state, macName: macName) {
          if fits {
            SendButton(authenticationMethod: checkedMethod, send: send)
          } else {
            ReviewButton { isReviewing = true }
          }
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .alignsLabelIcons()
    .padding(Rhythm.inset)
    .background(Color(.nightRaised), in: shape)
    .overlay { shape.strokeBorder(.separator, lineWidth: 1 / displayScale) }
    .sheet(isPresented: $isReviewing) {
      DraftReview(
        draft: draft,
        destination: destination,
        state: state,
        macName: macName,
        authenticationMethod: checkedMethod,
        send: send
      )
    }
    .onChange(of: state) {
      if state == .sent { isReviewing = false }
    }
  }
}

/// An unseen copy of the whole instruction, which tells how tall it is.
private struct TextMeasure: View {
  let text: String
  @Binding var height: CGFloat

  var body: some View {
    InstructionLine(text: text, identifier: "draft-text")
      .fixedSize(horizontal: false, vertical: true)
      .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
      .hidden()
  }
}

#Preview("Ready") {
  DraftCardPreview(state: .ready)
}

#Preview("Affects production, destination unknown") {
  DraftCardPreview(draft: SampleData.riskyDraft, destination: nil, state: .ready)
}

#Preview("Long") {
  DraftCardPreview(draft: SampleData.longDraft, state: .ready)
}

#Preview("Sending") {
  DraftCardPreview(state: .sending)
}

#Preview("Waiting for the Mac") {
  DraftCardPreview(state: .awaitingConfirmation)
}

#Preview("Not sent") {
  DraftCardPreview(state: .notSent(.unconfirmed))
}

#Preview("Sent") {
  DraftCardPreview(state: .sent)
}

private struct DraftCardPreview: View {
  var draft = SampleData.draft
  var destination: String? = "Website"
  let state: InstructionDelivery.State

  var body: some View {
    DraftCard(
      draft: draft,
      destination: destination,
      state: state,
      macName: "Studio",
      authenticationMethod: .faceID
    ) {}
    .padding()
    .preferredColorScheme(.dark)
  }
}
