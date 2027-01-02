import SwiftUI

/// Offers to call the agent on the paired Mac.
struct ReadyView: View {
  @Environment(WatchModel.self)
  private var model

  let macName: String

  var body: some View {
    VStack {
      Text(macName)
        .font(.headline)
      Button("Call Agent", systemImage: "phone.fill") {
        Task { await model.calls.placeCall() }
      }
      .buttonStyle(.borderedProminent)
      .accessibilityIdentifier("callAgent")
    }
  }
}

#Preview {
  ReadyView(macName: "Hephaestus").environment(WatchModel())
}
