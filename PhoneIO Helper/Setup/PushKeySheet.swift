import PhoneIOHelperKit
import SwiftUI
import UniformTypeIdentifiers

/// Takes the APNs key that lets the helper ring the phone.
struct PushKeySheet: View {
  private static let phoneAppIdentifier = "codes.tim.PhoneIO"
  private static let keyFileTypes = [UTType(filenameExtension: "p8") ?? .data]

  let model: SetupModel

  /// The key in use, which saving replaces.
  let current: PushConfiguration?

  @State private var keyFile: URL?
  @State private var keyID = ""
  @State private var teamID = ""
  @State private var appID = Self.phoneAppIdentifier
  @State private var isProduction = false
  @State private var isChoosingFile = false

  private var isComplete: Bool {
    keyFile != nil && !keyID.isEmpty && !teamID.isEmpty && !appID.isEmpty
  }

  private var explanation: LocalizedStringResource {
    current == nil
      ? "Choose or drag in the `.p8` file. The key is kept in your Keychain."
      : "A key is stored in your Keychain. Saving another replaces it."
  }

  var body: some View {
    KeySheet(
      model: model,
      title: "Apple push key",
      explanation: explanation,
      isComplete: isComplete,
      helpAnchor: .pushKey,
      saveIdentifier: "storePushKeyButton"
    ) {
      await store()
    } content: {
      Section {
        LabeledContent("Key file") {
          if let keyFile {
            Text(verbatim: keyFile.lastPathComponent)
              .fontDesign(.monospaced)
          }
          Button("Choose…") { isChoosingFile = true }
            .accessibilityIdentifier("choosePushKeyButton")
        }
        .dropDestination(for: URL.self) { files, _ in
          if let file = files.first { use(file) }
        }
        IdentifierField(
          title: "Key ID",
          text: $keyID,
          prompt: "10 characters",
          identifier: "pushKeyIDField"
        )
        IdentifierField(
          title: "Team ID",
          text: $teamID,
          prompt: "10 characters",
          identifier: "pushTeamIDField"
        )
        IdentifierField(title: "Bundle ID", text: $appID, identifier: "pushBundleIDField")
        Toggle("The iPhone app is signed for distribution", isOn: $isProduction)
          .accessibilityIdentifier("pushProductionToggle")
      } footer: {
        Link("Create a key on Apple’s developer website", destination: AppLinks.pushKeys)
      }
    }
    .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: Self.keyFileTypes) { result in
      switch result {
        case .success(let file): use(file)
        case .failure(let error): model.failure = Failure(error)
      }
    }
    .onAppear { fill(from: current) }
  }

  /// Takes the key file, and the key’s ID from its name when Apple named it.
  private func use(_ file: URL) {
    keyFile = file
    if let match = file.lastPathComponent.wholeMatch(of: /AuthKey_(?<id>\w+)\.p8/) {
      keyID = String(match.id)
    }
  }

  private func fill(from configuration: PushConfiguration?) {
    guard let configuration else { return }
    keyID = configuration.keyIdentifier
    teamID = configuration.teamIdentifier
    appID = configuration.appIdentifier
    isProduction = configuration.isProduction
  }

  private func store() async -> Bool {
    guard let keyFile else { return false }
    return await model.storePushKey(
      file: keyFile,
      configuration: .init(
        keyIdentifier: keyID,
        teamIdentifier: teamID,
        appIdentifier: appID,
        isProduction: isProduction
      )
    )
  }
}

/// A field for an identifier that Apple issues or reads, set in monospaced type.
private struct IdentifierField: View {
  let title: LocalizedStringKey
  @Binding var text: String
  var prompt: LocalizedStringKey?

  /// Names the field itself, apart from the row around it.
  let identifier: String

  var body: some View {
    LabeledContent(title) {
      TextField(title, text: $text, prompt: prompt.map { Text($0) })
        .labelsHidden()
        // The font design reaches the prompt too, so it waits for a value to apply to.
        .fontDesign(text.isEmpty ? nil : .monospaced)
        .accessibilityIdentifier(identifier)
    }
  }
}

#Preview("New key") {
  PushKeySheet(model: PreviewHelper.setupModel(), current: nil)
}

#Preview("Replacing a key") {
  PushKeySheet(model: PreviewHelper.setupModel(), current: PreviewHelper.ownKeySettings.push)
}
