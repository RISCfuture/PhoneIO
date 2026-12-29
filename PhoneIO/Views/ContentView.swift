import PhoneIOCore
import SwiftUI

/// Shows the paired Mac, or how to pair with one, and puts a call or a pairing request over it.
struct ContentView: View {
  @Environment(AppModel.self)
  private var model

  var body: some View {
    @Bindable var model = model
    @Bindable var calls = model.calls
    Group {
      if model.pairing == nil {
        PairingView()
      } else {
        HomeView()
      }
    }
    .fullScreenCover(item: .constant(calls.shownCall)) { call in
      CallView(call: call)
    }
    .callFeedback(for: calls.shownCall)
    .failureAlert($model.pairingFailure)
    .failureAlert($calls.failure)
    .alert(
      "Pair with This Mac?",
      isPresented: .constant(model.proposedPairing != nil),
      presenting: model.proposedPairing
    ) { invitation in
      Button("Pair") { model.acceptPairing(with: invitation) }
      Button("Don’t Pair", role: .cancel, action: model.declineProposedPairing)
    } message: { invitation in
      PairingProposalText(invitation: invitation, replacing: model.pairing)
    }
  }
}

/// Says which Mac asks to pair and what agreeing gives it.
private struct PairingProposalText: View {
  let invitation: PairingInvitation
  let replacing: PairingInvitation?

  var body: some View {
    if let replacing {
      Text(
        """
        \(invitation.origin) will be able to ring this phone and talk with you, in place of \
        \(replacing.origin). Agree only if your own Mac just showed you this code.
        """
      )
    } else {
      Text(
        """
        \(invitation.origin) will be able to ring this phone and talk with you. Agree only if your \
        own Mac just showed you this code.
        """
      )
    }
  }
}

extension PairingInvitation {
  /// The Mac as the link names it. A name proves nothing, and neither would an address, since any
  /// Mac that holds the link's token answers through the relay. The one thing shown beside the
  /// name is a relay that is not PhoneIO's own.
  fileprivate var origin: String {
    let name = macName.isEmpty ? String(localized: "A Mac") : String(localized: "“\(macName)”")
    guard linkRelay != Relay.standard else { return name }
    let relay = linkRelay.host() ?? linkRelay.absoluteString
    return String(localized: "\(name), reached through the relay at \(relay),")
  }
}

#Preview("Not paired") {
  ContentView()
    .environment(PreviewHelper.model(mac: .unpaired))
}

#Preview("Asked to pair") {
  let model = PreviewHelper.model(mac: .unpaired)
  model.open(PreviewHelper.pairingLink)
  return ContentView()
    .environment(model)
}

#Preview("Paired") {
  ContentView()
    .environment(PreviewHelper.model())
}
