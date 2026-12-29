import AppKit
import Observation
import PhoneIOHelperKit
import SwiftUI

/// Shares folders with calls: asks first about one that usually holds more than a project, refuses
/// one that always does, and says so when a folder could not be shared.
@Observable
final class FolderSharing {
  private static let escapeKey: UInt16 = 53

  /// The folders the person is asked about, if any.
  var question: Question? {
    didSet { watchForEscape() }
  }

  /// The last thing that went wrong, until the person dismisses it.
  var failure: Failure?

  private let preferences: PreferencesModel
  private var escapeWatch: Any?

  init(preferences: PreferencesModel) {
    self.preferences = preferences
  }

  /// Shares folders the person picked, asking about them only when one is broad.
  func share(_ folders: [URL]) {
    guard let question = question(about: folders) else { return }
    if question.isBroad { self.question = question } else { confirm(question) }
  }

  /// Asks whether to share a folder the person has seen only the name of.
  func ask(about folder: URL) {
    question = question(about: [folder])
  }

  func confirm(_ question: Question) {
    let folders = question.folders.map(\.path)
    Task {
      do {
        try await preferences.share(folders)
      } catch {
        failure = Failure(savingSettings: error)
      }
    }
  }

  /// The folders as they would be shared, or `nil` once `failure` says why one can’t be.
  private func question(about urls: [URL]) -> Question? {
    let folders = urls.map { FolderToShare($0.path(percentEncoded: false)) }
    do {
      for folder in folders { try folder.check() }
    } catch {
      failure = Failure(error)
      return nil
    }
    return folders.isEmpty ? nil : Question(folders: folders)
  }

  /// Has Escape cancel a question about a broad folder, whose Cancel button answers to Return: a
  /// button has only one key.
  private func watchForEscape() {
    if let escapeWatch { NSEvent.removeMonitor(escapeWatch) }
    escapeWatch = nil
    guard question?.isBroad == true else { return }
    escapeWatch = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard event.keyCode == Self.escapeKey else { return event }
      self?.question = nil
      return nil
    }
  }

  struct Question {
    let folders: [FolderToShare]

    /// Whether a folder among them usually holds more than a project.
    var isBroad: Bool { folders.contains { $0.breadth == .broad } }

    var title: String {
      if folders.count == 1, let folder = folders.first {
        let name = URL(filePath: folder.path).lastPathComponent
        return isBroad
          ? String(localized: "Share everything in “\(name)” with calls?")
          : String(localized: "Share “\(name)” with calls?")
      }
      return String(localized: "Share \(folders.count) folders with calls?")
    }

    /// The folders in full, and what sharing them means.
    var explanation: String {
      let paths = folders.map { URL(filePath: $0.path).abbreviatedPath }.joined(separator: "\n")
      let effect =
        isBroad
        ? String(
          localized:
            "This usually holds much more than a project. A call could read any file in it, and sends the agent’s last message and the files you ask about to OpenAI."
        )
        : String(
          localized:
            "PhoneIO can then call you about sessions in this folder. A call sends the agent’s last message, and the files you ask about, to OpenAI."
        )
      return paths + "\n\n" + effect
    }
  }
}

/// Answers a question about sharing. Return shares a project’s folder but backs away from a broad
/// one.
struct SharingButtons: View {
  let question: FolderSharing.Question
  let share: () -> Void

  var body: some View {
    if question.isBroad {
      Button("Cancel", role: .cancel) {}
        .keyboardShortcut(.defaultAction)
      Button("Share Folder", action: share)
    } else {
      Button("Share Folder", action: share)
        .keyboardShortcut(.defaultAction)
      Button("Cancel", role: .cancel) {}
    }
  }
}

extension View {
  /// Shows what sharing folders asks and what went wrong with it.
  func folderSharing(_ sharing: FolderSharing) -> some View {
    modifier(FolderSharingAlerts(sharing: sharing))
  }
}

private struct FolderSharingAlerts: ViewModifier {
  @Bindable var sharing: FolderSharing

  func body(content: Content) -> some View {
    content
      .alert(
        Text(sharing.question?.title ?? ""),
        isPresented: $sharing.question.isPresent(),
        presenting: sharing.question
      ) { question in
        SharingButtons(question: question) { sharing.confirm(question) }
      } message: { question in
        Text(question.explanation)
      }
      .failureAlert($sharing.failure)
  }
}

extension URL {
  /// The path with the home folder as `~`.
  var abbreviatedPath: String {
    let path = path(percentEncoded: false)
    let home = Self.homeDirectory.path(percentEncoded: false)
    return path.hasPrefix(home) ? "~/" + path.dropFirst(home.count) : path
  }
}
