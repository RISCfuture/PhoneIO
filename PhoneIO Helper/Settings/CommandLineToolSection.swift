import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Installs the `phoneio` command, or says where it is.
struct CommandLineToolSection: View {
  @Environment(\.appearsActive)
  private var appearsActive

  @Bindable var model: CommandLineToolModel

  @State private var isChoosingFolder = false

  var body: some View {
    Section {
      LabeledContent {
        if let installed = model.installed {
          Button("Show in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([installed])
          }
          .accessibilityIdentifier("showToolButton")
        } else {
          Button("Install…") { isChoosingFolder = model.canInstall() }
            .accessibilityIdentifier("installToolButton")
        }
      } label: {
        Text("Command-line tool")
        if let installed = model.installed {
          let path = Text(verbatim: installed.path(percentEncoded: false)).fontDesign(.monospaced)
          Text("Installed at \(path)")
            .accessibilityIdentifier("toolLocation")
        } else {
          Text("Use `phoneio` in Terminal to check sessions and place calls.")
        }
      }
      if let command = model.administratorCommand {
        AdministratorCommand(command: command)
      }
    }
    .onChange(of: appearsActive, initial: true) { model.refresh() }
    .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { result in
      switch result {
        case .success(let folder): model.install(in: folder)
        case .failure(let error): model.failure = Failure(error)
      }
    }
    .fileDialogDefaultDirectory(model.folder)
    .fileDialogMessage("Choose a folder on your PATH for the phoneio command.")
    .fileDialogConfirmationLabel("Install")
    .alert(
      "Replace the existing phoneio command?",
      isPresented: $model.replacement.isPresent(),
      presenting: model.replacement
    ) { replacement in
      Button("Replace", role: .destructive) {
        model.install(in: replacement.folder, replacesOthers: true)
      }
      Button("Cancel", role: .cancel) {}
    } message: { replacement in
      Text(
        "\(replacement.link.path(percentEncoded: false)) leads to \(replacement.destination), which PhoneIO did not install."
      )
    }
    .failureAlert($model.failure)
  }
}

/// The command that installs the tool where only an administrator may write.
private struct AdministratorCommand: View {
  let command: String

  var body: some View {
    LabeledContent {
      Button("Copy") {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
      }
      .accessibilityIdentifier("copyToolCommandButton")
    } label: {
      Text("That folder needs administrator access. Run this command in Terminal:")
      Text(verbatim: command)
        .monospaced()
        .textSelection(.enabled)
    }
  }
}

#Preview {
  Form { CommandLineToolSection(model: CommandLineToolModel(defaultFolder: .temporaryDirectory)) }
    .settingsPane()
}
