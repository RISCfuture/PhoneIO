import PhoneIOCore
import SwiftUI

/// Says that what follows is an instruction, and for which project.
struct DraftTitle: View {
  let destination: String?

  var body: some View {
    Self.words(for: destination)
      .font(.headline)
      .dynamicTypeSize(...DynamicTypeSize.accessibility1)
      .accessibilityAddTraits(.isHeader)
      .accessibilityIdentifier("draft-destination")
  }

  static func words(for destination: String?) -> Text {
    if let destination {
      Text("Instruction for \(destination)")
    } else {
      Text("Instruction")
    }
  }
}

/// Says why the instruction takes more than a spoken yes.
struct RiskLine: View {
  let risk: InstructionRisk?

  var body: some View {
    Label {
      Group {
        switch risk {
          case .production: Text("Affects production")
          case .hardToUndo, nil: Text("Hard to undo")
          case .unclear: Text("May be risky")
        }
      }
      .bold()
    } icon: {
      WarningIcon()
    }
    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    .accessibilityIdentifier("draft-risk")
  }
}

private struct WarningIcon: View {
  var body: some View {
    Image(systemName: "exclamationmark.triangle")
      .foregroundStyle(.caution)
      .accessibilityHidden(true)
  }
}

/// The instruction in full, behind the prompt chevron.
struct InstructionLine: View {
  let text: String
  let identifier: String

  var body: some View {
    Label {
      Text(text)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier(identifier)
    } icon: {
      BrandSymbol.prompt.image
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
    }
  }
}

/// Why the last attempt to send the instruction came to nothing.
struct NotSentLine: View {
  let failure: InstructionDelivery.Failure
  let macName: String

  var body: some View {
    Label {
      failure.report(mac: macName)
    } icon: {
      WarningIcon()
    }
    .accessibilityIdentifier("draft-not-sent")
  }
}

/// Says that the instruction reached its session.
struct SentLine: View {
  let destination: String?

  var body: some View {
    Label {
      if let destination {
        Text("Sent to \(destination)")
      } else {
        Text("Sent")
      }
    } icon: {
      Image(systemName: "checkmark.circle.fill")
        .foregroundStyle(.signalText)
        .accessibilityHidden(true)
    }
    .font(.headline)
    .accessibilityIdentifier("draft-sent")
  }
}

/// The button that acts on the instruction, with how sending is going in its place while that is
/// under way.
struct DraftAction<Control: View>: View {
  let state: InstructionDelivery.State
  let macName: String
  @ViewBuilder let button: Control

  var body: some View {
    Group {
      if state.allowsSending {
        button
      } else {
        // The unseen button keeps its room, so that the card holds its height.
        button
          .hidden()
          .overlay { SendProgress(state: state, macName: macName) }
      }
    }
    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
  }
}

private struct SendProgress: View {
  let state: InstructionDelivery.State
  let macName: String

  var body: some View {
    HStack(spacing: Rhythm.pair) {
      ProgressView()
      if state == .awaitingConfirmation {
        Text("Waiting for \(macName)…")
      } else {
        Text("Sending…")
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("draft-progress")
  }
}

/// The button that sends the instruction.
struct SendButton: View {
  /// How the phone checks the person first, when the instruction calls for that.
  let authenticationMethod: AuthenticationMethod?
  let send: () -> Void

  var body: some View {
    Button(action: send) {
      SendButtonLabel(authenticationMethod: authenticationMethod)
        .frame(maxWidth: .infinity)
    }
    .controlSize(.large)
    .signalProminent()
    // Within the cap, so the icon’s column is sized for the button’s text.
    .alignsLabelIcons()
    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    .accessibilityIdentifier("send-draft")
  }
}

private struct SendButtonLabel: View {
  let authenticationMethod: AuthenticationMethod?

  var body: some View {
    if let authenticationMethod {
      Label(authenticationMethod.sendTitle, systemImage: authenticationMethod.symbolName)
    } else {
      Text("Send")
    }
  }
}

/// The button that opens an instruction too long to show on its card, where it stands in for the
/// button that sends.
struct ReviewButton: View {
  let review: () -> Void

  var body: some View {
    Button(action: review) {
      Text("Review Instruction…")
        .frame(maxWidth: .infinity)
    }
    .controlSize(.large)
    .signalProminent()
    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    .accessibilityIdentifier("review-draft")
  }
}

extension View {
  /// Gives the icons of the labels inside one column, so that the lines beside them share an edge.
  func alignsLabelIcons() -> some View {
    modifier(LabelIconColumn())
  }
}

private struct LabelIconColumn: ViewModifier {
  @ScaledMetric private var width: CGFloat = 22

  func body(content: Content) -> some View {
    content
      .labelReservedIconWidth(width)
      .labelIconToTitleSpacing(Rhythm.pair)
  }
}

extension AuthenticationMethod {
  fileprivate var sendTitle: LocalizedStringKey {
    switch self {
      case .faceID: "Send with Face ID"
      case .touchID: "Send with Touch ID"
      case .passcode: "Send with Passcode"
    }
  }
}

#Preview("Parts") {
  VStack(alignment: .leading, spacing: Rhythm.part) {
    DraftTitle(destination: "Website")
    RiskLine(risk: SampleData.riskyDraft.risk)
    InstructionLine(text: SampleData.riskyDraft.text, identifier: "draft-text")
    NotSentLine(failure: .unconfirmed, macName: "Studio")
    SentLine(destination: "Website")
    DraftAction(state: .sending, macName: "Studio") { SendButton(authenticationMethod: nil) {} }
    ReviewButton {}
  }
  .padding()
}
