import PhoneIOCore
import SwiftUI

/// The call under way, on the night in both appearances, as the system’s call screen is dark: who it is with, what is being
/// said, the drafted instruction and the controls.
///
/// The instruction stays in view above the controls, except at the accessibility text sizes, where
/// it needs the room to scroll with the captions.
struct CallView: View {
  let call: OngoingCall

  @Environment(AppModel.self)
  private var model
  @Environment(\.dynamicTypeSize)
  private var dynamicTypeSize

  private var projectName: String? { model.sessions[key: call.subject]?.projectName }
  private var scrollsInstruction: Bool { dynamicTypeSize.isAccessibilitySize }
  /// How the card changes. Inside the captions it changes at once, since an animated change there
  /// keeps the list from following it.
  private var cardAnimation: Animation? { scrollsInstruction ? nil : .default }

  private var isAwaitingFirstWords: Bool { call.captions.isEmpty && call.delivery == nil }

  var body: some View {
    VStack(spacing: 0) {
      CallHeader(
        projectName: projectName,
        connectedAt: call.connectedAt,
        isMuted: call.isMuted,
        silence: call.silence
      )
      CaptionList(
        captions: call.captions,
        footerAwaitsPerson: scrollsInstruction && call.delivery?.state.allowsSending == true
      ) {
        if scrollsInstruction {
          PendingDraft(delivery: call.delivery, draftSubject: call.draftSubject)
        }
      }
      .overlay {
        if isAwaitingFirstWords { CallPlaceholder(isConnecting: call.phase == .connecting) }
      }
      VStack(spacing: Rhythm.margin) {
        if !scrollsInstruction {
          PendingDraft(delivery: call.delivery, draftSubject: call.draftSubject)
        }
        CallControls(call: call, calls: model.calls)
      }
      .padding([.horizontal, .bottom])
      // The card takes the height it needs, and the captions what is left.
      .layoutPriority(1)
    }
    .background(Color(.night))
    .preferredColorScheme(.dark)
    .animation(cardAnimation, value: call.draft)
    .animation(cardAnimation, value: call.delivery?.state)
    .keepsScreenReady(isOnSpeaker: call.isOnSpeaker)
  }
}

/// The call’s drafted instruction, once there is one.
private struct PendingDraft: View {
  let delivery: InstructionDelivery?

  /// The session the draft is for.
  let draftSubject: SessionKey?

  @Environment(AppModel.self)
  private var model

  private var destination: String? { model.sessions[key: draftSubject]?.projectName }

  var body: some View {
    if let delivery {
      DraftCard(
        draft: delivery.draft,
        destination: destination,
        state: delivery.state,
        macName: model.pairing?.displayName ?? "",
        authenticationMethod: model.authenticationMethod
      ) {
        Task { await model.calls.send(delivery.draft) }
      }
      .id(delivery.draft.id)
      .transition(.blurReplace)
    }
  }
}

#Preview("Talking") {
  CallView(call: PreviewHelper.call())
    .environment(PreviewHelper.model())
}

#Preview("Instruction") {
  CallView(call: PreviewHelper.call(draft: SampleData.draft))
    .environment(PreviewHelper.model())
}

#Preview("Long instruction") {
  CallView(call: PreviewHelper.call(draft: SampleData.longDraft))
    .environment(PreviewHelper.model())
}

#Preview("Connecting") {
  CallView(call: OngoingCall(id: CallID(), phase: .connecting))
    .environment(PreviewHelper.model())
}
