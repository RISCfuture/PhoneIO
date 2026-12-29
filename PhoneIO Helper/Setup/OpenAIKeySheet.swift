import PhoneIOHelperKit
import SwiftUI

/// Takes the OpenAI API key that pays for calls.
struct OpenAIKeySheet: View {
  let model: SetupModel

  @State private var key = ""

  private var trimmedKey: String {
    key.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private var explanation: LocalizedStringResource {
    model.finished.contains(.openAIKey)
      ? "A key is stored in your Keychain. Saving another replaces it."
      : "The key is kept in your Keychain and sent only to OpenAI."
  }

  var body: some View {
    KeySheet(
      model: model,
      title: "OpenAI API key",
      explanation: explanation,
      isComplete: !trimmedKey.isEmpty,
      helpAnchor: .openAIKey,
      saveIdentifier: "storeOpenAIKeyButton"
    ) {
      await model.storeOpenAIKey(trimmedKey)
    } content: {
      Section {
        LabeledContent("API key") {
          SecureField("API key", text: $key, prompt: Text(verbatim: "sk-…"))
            .labelsHidden()
            .fontDesign(.monospaced)
            .accessibilityIdentifier("openAIKeyField")
          PasteButton(payloadType: String.self) { strings in
            key = strings.first ?? key
          }
          .labelStyle(.iconOnly)
          .help("Paste the key")
        }
      } footer: {
        Link("Create a key on OpenAI’s website", destination: AppLinks.openAIKeys)
      }
    }
  }
}

#Preview("No key") {
  OpenAIKeySheet(model: PreviewHelper.setupModel())
}

#Preview("Replacing a key") {
  OpenAIKeySheet(model: PreviewHelper.setupModel(finished: [.openAIKey]))
}
