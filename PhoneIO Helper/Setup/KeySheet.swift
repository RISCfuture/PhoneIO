import SwiftUI

/// A sheet that takes a key: a form over Cancel and Save, which closes once the key is stored.
struct KeySheet<Content: View>: View {
  @Environment(\.dismiss)
  private var dismiss

  @Bindable var model: SetupModel

  let title: LocalizedStringResource

  let explanation: LocalizedStringResource

  /// Whether there is enough to save.
  let isComplete: Bool

  let helpAnchor: HelpAnchor

  let saveIdentifier: String

  /// Stores the key and says whether that worked.
  let save: () async -> Bool

  @ContentBuilder let content: Content

  @State private var isSaving = false

  var body: some View {
    SheetScaffold(title: title, explanation: explanation, helpAnchor: helpAnchor) {
      Form { content }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .scrollContentBackground(.hidden)
        // The sheet provides the margin that a grouped form would add around itself.
        .padding(.horizontal, -Rhythm.margin)
        .padding(.vertical, -Rhythm.part)
    } actions: {
      Button("Cancel", role: .cancel) { dismiss() }
        .keyboardShortcut(.cancelAction)
        .accessibilityIdentifier("cancelKeyButton")
      Button("Save") { Task { await saveAndClose() } }
        .keyboardShortcut(.defaultAction)
        .disabled(!isComplete || isSaving)
        .accessibilityIdentifier(saveIdentifier)
    }
    .failureAlert($model.failure)
  }

  private func saveAndClose() async {
    isSaving = true
    defer { isSaving = false }
    if await save() { dismiss() }
  }
}
