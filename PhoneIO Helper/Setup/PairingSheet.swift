import PhoneIOCore
import PhoneIOHelperKit
import SwiftUI

/// Shows the code that pairs an iPhone with this Mac, and unpairs it.
struct PairingSheet: View {
  /// The height of the pairing code and the line under it, which every state keeps so that the
  /// sheet holds still.
  private static let stageHeight: CGFloat = 320
  private static let registrationPollInterval: Duration = .seconds(2)

  @Environment(\.dismiss)
  private var dismiss

  @Bindable var model: SetupModel

  @State private var isConfirmingUnpair = false

  private var title: LocalizedStringResource {
    model.isPhonePaired ? "Paired iPhone" : "Pair your iPhone"
  }

  private var explanation: LocalizedStringResource? {
    if model.isPhonePaired { return nil }
    if model.invitation != nil { return "Scan this code with your iPhone’s camera." }
    return """
      Your iPhone reaches this Mac through Tailscale when both use it, and through PhoneIO’s \
      relay, encrypted end to end, when they don’t.
      """
  }

  var body: some View {
    SheetScaffold(title: title, explanation: explanation, helpAnchor: .pairing) {
      PairingStage(model: model) { isConfirmingUnpair = true }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frame(height: Self.stageHeight)
    } actions: {
      if model.isPhonePaired {
        Button("Done") { dismiss() }
          .keyboardShortcut(.defaultAction)
          .accessibilityIdentifier("donePairingButton")
      } else {
        Button("Cancel", role: .cancel) { dismiss() }
          .keyboardShortcut(.cancelAction)
          .accessibilityIdentifier("cancelPairingButton")
        if model.invitation == nil {
          Button("Show Pairing Code") { Task { await model.showPairingCode() } }
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("showPairingCodeButton")
        }
      }
    }
    .onExitCommand { dismiss() }
    .onDisappear { model.hidePairingCode() }
    .confirmationDialog("Unpair your iPhone?", isPresented: $isConfirmingUnpair) {
      Button("Unpair", role: .destructive) { Task { await model.unpair() } }
    } message: {
      Text("PhoneIO can’t call your iPhone until you pair it again with a new code.")
    }
    .failureAlert($model.failure)
    .task(id: model.invitation?.url) { await awaitRegistration() }
  }

  private func awaitRegistration() async {
    while model.invitation != nil, !model.isPhonePaired {
      do {
        try await Task.sleep(for: Self.registrationPollInterval)
      } catch {
        return
      }
      await model.refresh()
    }
  }
}

/// The paired phone, the pairing code or, before either, how to get to it.
private struct PairingStage: View {
  let model: SetupModel
  let unpair: () -> Void

  var body: some View {
    if model.isPhonePaired {
      PairedPhone(
        name: model.phoneName,
        awaitsRegistration: model.awaitsPhoneRegistration,
        unpair: unpair
      )
    } else if let invitation = model.invitation {
      PairingCode(invitation: invitation)
    } else {
      PairingInstructions()
    }
  }
}

private struct PairingInstructions: View {
  var body: some View {
    VStack(alignment: .leading, spacing: Rhythm.part) {
      Label("Install PhoneIO on your iPhone.", systemImage: "1.circle")
      Label("Show the pairing code and scan it.", systemImage: "2.circle")
    }
  }
}

private struct PairingCode: View {
  let invitation: PairingInvitation

  var body: some View {
    VStack(spacing: Rhythm.part) {
      QRCodeView(message: invitation.url.absoluteString)
      HStack(spacing: Rhythm.pair) {
        ProgressView()
          .controlSize(.small)
        Text("Waiting for your iPhone…")
          .foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity)
  }
}

private struct PairedPhone: View {
  let name: String?
  let awaitsRegistration: Bool
  let unpair: () -> Void

  var body: some View {
    HStack(spacing: Rhythm.part) {
      Label {
        VStack(alignment: .leading, spacing: Rhythm.line) {
          if let name {
            Text("“\(name)” is paired")
          } else {
            Text("Your iPhone is paired")
          }
          Group {
            if awaitsRegistration {
              Text("Open PhoneIO on your iPhone to finish setting up calls.")
            } else {
              Text("It rings when a session is ready for you and you’re away from this Mac.")
            }
          }
          .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
      } icon: {
        Image(systemName: awaitsRegistration ? "circle.dotted" : "checkmark.circle.fill")
          .foregroundStyle(
            awaitsRegistration ? AnyShapeStyle(.secondary) : AnyShapeStyle(.signalText)
          )
          .accessibilityHidden(true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Button(role: .destructive, action: unpair) {
        Text("Unpair…")
          .foregroundStyle(.red)
      }
      .fixedSize()
      .accessibilityIdentifier("unpairButton")
    }
  }
}

#Preview("Not paired") {
  PairingSheet(model: PreviewHelper.setupModel())
}

#Preview("Showing the code") {
  PairingSheet(model: PreviewHelper.setupModel(invitation: PreviewHelper.invitation))
}

#Preview("Waiting for the iPhone to register") {
  PairingSheet(model: PreviewHelper.setupModel(awaitsPhoneRegistration: true))
}

#Preview("Paired") {
  PairingSheet(model: PreviewHelper.setupModel(finished: [.phone]))
}
