import PhoneIOHelperKit
import PhoneIORelayProtocol
import SwiftUI

/// How the Mac makes the phone ring: through a relay, or with the person’s own push key.
struct RingMethodSection: View {
  let model: PreferencesModel
  let setup: SetupModel

  @State private var isTakingPushKey = false

  var body: some View {
    Section("How your iPhone rings") {
      if let relay = model.settings.relay {
        RelayInUse(relay: relay) { isTakingPushKey = true }
      } else if let push = model.settings.push {
        OwnKeyInUse(keyID: push.keyIdentifier) {
          isTakingPushKey = true
        } useRelay: {
          Task { await useRelay() }
        }
      }
    }
    .sheet(isPresented: $isTakingPushKey) {
      PushKeySheet(model: setup, current: model.settings.push)
    }
  }

  private func useRelay() async {
    do {
      try await setup.ringThroughRelay()
    } catch {
      model.failure = Failure(error)
    }
  }
}

private struct RelayInUse: View {
  let relay: URL
  let useOwnKey: () -> Void

  var body: some View {
    LabeledContent {
      Button("Use My Own Push Key…", action: useOwnKey)
        .accessibilityIdentifier("useOwnPushKeyButton")
    } label: {
      if relay == Relay.standard {
        Text("PhoneIO’s relay")
        Text("No Apple push key is needed.")
          .accessibilityIdentifier("ringMethodDetail")
      } else {
        Text("Another relay")
        Text(verbatim: relay.host() ?? relay.absoluteString)
          .monospaced()
          .accessibilityIdentifier("ringMethodDetail")
      }
    }
  }
}

private struct OwnKeyInUse: View {
  let keyID: String
  let replace: () -> Void
  let useRelay: () -> Void

  var body: some View {
    LabeledContent {
      Button("Replace…", action: replace)
        .accessibilityIdentifier("replacePushKeyButton")
      Button("Use PhoneIO’s Relay", action: useRelay)
        .accessibilityIdentifier("useRelayButton")
    } label: {
      Text("Your own push key")
    }
    LabeledContent("Key ID") {
      Text(verbatim: keyID)
        .monospaced()
        .textSelection(.enabled)
        .accessibilityIdentifier("ringMethodDetail")
    }
  }
}

#Preview("PhoneIO’s relay") {
  Form {
    RingMethodSection(
      model: PreviewHelper.preferencesModel(),
      setup: PreviewHelper.setupModel()
    )
  }
  .settingsPane()
}

#Preview("Another relay") {
  Form {
    RingMethodSection(
      model: PreviewHelper.preferencesModel(PreviewHelper.otherRelaySettings),
      setup: PreviewHelper.setupModel()
    )
  }
  .settingsPane()
}

#Preview("Own push key") {
  Form {
    RingMethodSection(
      model: PreviewHelper.preferencesModel(PreviewHelper.ownKeySettings),
      setup: PreviewHelper.setupModel()
    )
  }
  .settingsPane()
}
