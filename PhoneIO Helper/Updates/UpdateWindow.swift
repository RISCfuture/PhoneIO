import SwiftUI

/// The Software Update window, which follows an update from its download to the restart.
struct UpdateWindow: View {
  let updates: GitHubUpdates

  var body: some View {
    if let installation = updates.installation {
      UpdateProgress(
        phase: installation.phase,
        install: { Task { await installation.install() } },
        relaunch: updates.relaunch
      )
      .onDisappear(perform: updates.endInstallation)
    }
  }
}

/// Opens the Software Update window whenever an update starts.
struct OpensUpdateWindow: ViewModifier {
  let updates: GitHubUpdates

  private let windows = WindowOpener()

  func body(content: Content) -> some View {
    content.onChange(of: updates.installation != nil) { _, isUpdating in
      if isUpdating { windows.open(.update) }
    }
  }
}

/// How far along an update is, and what the person can do about it.
private struct UpdateProgress: View {
  let phase: UpdateInstallation.Phase
  let install: () -> Void
  let relaunch: () -> Void

  @Environment(\.dismiss)
  private var dismiss

  var body: some View {
    switch phase {
      case .downloading(let fraction):
        SheetScaffold(title: "Downloading the update…", helpAnchor: nil) {
          ProgressView(value: fraction)
        } actions: {
          Button("Cancel", role: .cancel) { dismiss() }
            .keyboardShortcut(.cancelAction)
        }
      case .downloaded:
        SheetScaffold(
          title: "The update is ready to install",
          explanation: "PhoneIO Helper checks that it is genuine before installing it.",
          helpAnchor: .updates
        ) {
        } actions: {
          Button("Cancel", role: .cancel) { dismiss() }
            .keyboardShortcut(.cancelAction)
          Button("Install Update", action: install)
            .keyboardShortcut(.defaultAction)
        }
      case .installing:
        SheetScaffold(title: "Checking and installing the update…", helpAnchor: nil) {
          ProgressView().progressViewStyle(.linear)
        } actions: {
        }
        .windowDismissBehavior(.disabled)
      case .installed:
        SheetScaffold(
          title: "The update is installed",
          explanation: "Restart PhoneIO Helper to use it.",
          helpAnchor: nil
        ) {
        } actions: {
          Button("Later", role: .cancel) { dismiss() }
            .keyboardShortcut(.cancelAction)
          Button("Restart Now", action: relaunch)
            .keyboardShortcut(.defaultAction)
        }
      case .failed(let failure):
        SheetScaffold(title: "\(failure.title)", helpAnchor: .updates) {
          Text(failure.detail)
            .fixedSize(horizontal: false, vertical: true)
        } actions: {
          Button("OK") { dismiss() }
            .keyboardShortcut(.defaultAction)
        }
    }
  }
}

#Preview("Downloading") {
  UpdateProgress(phase: .downloading(fraction: 0.4), install: {}, relaunch: {})
}

#Preview("Downloaded") {
  UpdateProgress(phase: .downloaded(URL(filePath: "/")), install: {}, relaunch: {})
}

#Preview("Failed") {
  UpdateProgress(
    phase: .failed(
      Failure(title: "The update couldn’t be verified.", detail: "It wasn’t signed.")
    ),
    install: {},
    relaunch: {}
  )
}
