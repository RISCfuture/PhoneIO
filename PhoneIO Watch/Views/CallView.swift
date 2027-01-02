import PhoneIOCore
import SwiftUI

/// The call under way: what it is waiting on, the drafted instruction, and the controls.
struct CallView: View {
  @Environment(WatchModel.self)
  private var model

  let call: WatchCall

  var body: some View {
    ScrollView {
      VStack {
        CallStatusText(call: call)
        if let delivery = call.delivery {
          DraftCard(delivery: delivery) { Task { await model.calls.sendDraft() } }
        }
        HStack {
          Button(
            call.isMuted ? "Unmute" : "Mute",
            systemImage: call.isMuted ? "mic.slash.fill" : "mic.fill"
          ) {
            Task { await model.calls.toggleMute() }
          }
          .accessibilityIdentifier("mute")
          Button("Hang Up", systemImage: "phone.down.fill", role: .destructive) {
            Task { await model.calls.hangUp() }
          }
          .tint(.red)
          .accessibilityIdentifier("hangUp")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderedProminent)
      }
    }
  }
}

private struct CallStatusText: View {
  let call: WatchCall

  var body: some View {
    switch (call.phase, call.lull) {
      case (.ringing, _), (.connecting, _): Text("Calling…")
      case (.talking, .working): Text("Working…")
      case (.talking, .holding): Text("Holding the line…")
      case (.talking, nil): Text("On a call")
    }
  }
}

/// The instruction the agent worded, with the tap that sends it.
private struct DraftCard: View {
  let delivery: InstructionDelivery
  let send: () -> Void

  var body: some View {
    VStack(alignment: .leading) {
      Text(delivery.draft.text)
        .font(.footnote)
      if delivery.state == .sent {
        Label("Sent", systemImage: "checkmark")
          .foregroundStyle(.secondary)
      } else if delivery.draft.needsTap {
        Text("This instruction needs Face ID, which a call on your watch can’t ask for.")
          .font(.footnote)
          .foregroundStyle(.secondary)
      } else {
        Button("Send", action: send)
          .disabled(!delivery.state.allowsSending)
          .accessibilityIdentifier("sendDraft")
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

#Preview("Connecting") {
  CallView(call: WatchCall(id: CallID())).environment(WatchModel())
}

#Preview("Talking, with a draft") {
  CallView(call: .previewWithDraft).environment(WatchModel())
}
