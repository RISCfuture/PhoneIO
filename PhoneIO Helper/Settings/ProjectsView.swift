import AppKit
import PhoneIOHelperKit
import SwiftUI
import UniformTypeIdentifiers

/// Settings ▸ Projects: the folders opted in to calls.
struct ProjectsView: View {
  private static let listHeight: CGFloat = 220

  let model: PreferencesModel

  @State private var sharing: FolderSharing
  @State private var selection: Set<String> = []
  @State private var isChoosingFolders = false
  @State private var isDropTargeted = false

  private var folders: [String] {
    model.settings.projects.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
  }

  var body: some View {
    VStack(alignment: .leading) {
      Text("Call me about sessions in these folders:")
      FolderList(folders: folders, selection: $selection, remove: remove)
        .frame(height: Self.listHeight)
        .overlay { if isDropTargeted { DropHighlight() } }
        .dropDestination(for: URL.self) { items, _ in
          share(items)
        }
        .onDropSessionUpdated { session in
          isDropTargeted = session.isOverDestination
        }
      ListButtons(canRemove: !selection.isEmpty) {
        isChoosingFolders = true
      } remove: {
        remove(selection)
      }
      Text(
        "A call sends the agent’s last message, and the files you ask about, to OpenAI. Nothing from any other folder is sent to OpenAI."
      )
      .font(.callout)
      .foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
    }
    .scenePadding()
    .fileImporter(
      isPresented: $isChoosingFolders,
      allowedContentTypes: [.folder],
      allowsMultipleSelection: true
    ) { result in
      switch result {
        case .success(let folders): sharing.share(folders)
        case .failure(let error): sharing.failure = Failure(error)
      }
    }
    .fileDialogConfirmationLabel("Add")
    .folderSharing(sharing)
  }

  init(model: PreferencesModel) {
    self.model = model
    _sharing = State(initialValue: FolderSharing(preferences: model))
  }

  private func remove(_ folders: Set<String>) {
    model.stopSharing(folders)
    selection.subtract(folders)
  }

  /// Shares the folders among the items dropped on the list.
  private func share(_ items: [URL]) {
    sharing.share(items.filter(\.hasDirectoryPath))
  }
}

private struct FolderList: View {
  let folders: [String]
  @Binding var selection: Set<String>
  let remove: (Set<String>) -> Void

  var body: some View {
    List(folders, id: \.self, selection: $selection) { folder in
      FolderRow(folder: folder)
    }
    .listStyle(.bordered)
    .contextMenu(forSelectionType: String.self) { folders in
      if !folders.isEmpty {
        Button("Show in Finder") { showInFinder(folders) }
        Divider()
        Button("Remove", role: .destructive) { remove(folders) }
      }
    } primaryAction: { folders in
      showInFinder(folders)
    }
    .onDeleteCommand { remove(selection) }
    .overlay {
      if folders.isEmpty {
        ContentUnavailableView(
          "No Shared Folders",
          systemImage: "folder",
          description: Text("Drag project folders here, or click the Add button.")
        )
      }
    }
    .accessibilityIdentifier("projectsList")
  }

  private func showInFinder(_ folders: Set<String>) {
    NSWorkspace.shared.activateFileViewerSelecting(folders.map { URL(filePath: $0) })
  }
}

private struct FolderRow: View {
  @ScaledMetric private var iconSide = 24

  let folder: String

  private var url: URL { URL(filePath: folder, directoryHint: .isDirectory) }

  /// The folder around this one, with the home folder as `~`.
  private var location: String { url.deletingLastPathComponent().abbreviatedPath }

  var body: some View {
    Label {
      VStack(alignment: .leading) {
        Text(verbatim: url.lastPathComponent)
          .accessibilityIdentifier("project-\(url.lastPathComponent)")
        Text(verbatim: location)
          .font(.subheadline)
          .monospaced()
          .foregroundStyle(.secondary)
          .truncationMode(.middle)
          .lineLimit(1)
      }
    } icon: {
      Image(nsImage: NSWorkspace.shared.icon(forFile: folder))
        .resizable()
        .frame(width: iconSide, height: iconSide)
    }
    .help(Text(verbatim: folder))
  }
}

/// The + and − buttons under the list.
private struct ListButtons: View {
  let canRemove: Bool
  let add: () -> Void
  let remove: () -> Void

  var body: some View {
    HStack {
      Button("Add Folder…", systemImage: "plus", action: add)
        .help("Share a folder with calls")
        .accessibilityIdentifier("addProjectButton")
      Button("Remove", systemImage: "minus", action: remove)
        .disabled(!canRemove)
        .help("Stop sharing the selected folders")
        .accessibilityIdentifier("removeProjectButton")
      Spacer()
    }
    .labelStyle(.iconOnly)
    .buttonStyle(.borderless)
  }
}

/// Tints the list while folders are dragged over it.
private struct DropHighlight: View {
  var body: some View {
    Rectangle()
      .fill(.tint.opacity(0.15))
      .allowsHitTesting(false)
  }
}

extension DropSession {
  /// Whether what is dragged is over the destination and may still be dropped.
  fileprivate var isOverDestination: Bool {
    switch phase {
      case .entering, .active: true
      default: false
    }
  }
}

#Preview("Shared folders") {
  ProjectsView(model: PreviewHelper.preferencesModel(PreviewHelper.settings))
}

#Preview("No folders") {
  ProjectsView(model: PreviewHelper.preferencesModel())
}
