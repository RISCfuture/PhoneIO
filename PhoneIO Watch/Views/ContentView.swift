import PhoneIOCore
import SwiftUI

struct ContentView: View {
  @Environment(WatchModel.self)
  private var model

  var body: some View {
    @Bindable var calls = model.calls
    Group {
      if let call = model.calls.shownCall {
        CallView(call: call)
      } else if let invitation = model.pairing.invitation {
        ReadyView(
          macName: invitation.macName.isEmpty ? String(localized: "Your Mac") : invitation.macName
        )
      } else {
        ContentUnavailableView(
          "Not Paired",
          systemImage: "iphone",
          description: Text("Pair PhoneIO on your iPhone with your Mac to call from here.")
        )
      }
    }
    .alert(
      calls.failure?.errorDescription ?? "",
      isPresented: Binding {
        calls.failure != nil
      } set: {
        if !$0 { calls.failure = nil }
      },
      presenting: calls.failure
    ) { _ in
      Button("OK") {}
    } message: {
      Text($0.failureReason ?? "")
    }
  }
}

#Preview("Ready") {
  ContentView().environment(WatchModel(pairing: WatchPairing(invitation: .preview)))
}

#Preview("Not paired") {
  ContentView().environment(WatchModel())
}
