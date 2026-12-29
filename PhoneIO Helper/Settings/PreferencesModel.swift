import Observation
import PhoneIOHelperKit
import SwiftUI

/// Edits the helper’s settings that are not secret, saving each change as it is made.
@Observable
final class PreferencesModel {
  /// The last thing that went wrong, until the person dismisses it.
  var failure: Failure?

  private(set) var settings: HelperSettings

  private let store: SettingsStore

  /// How many changes are on their way to the file. Until they arrive, what the file holds is
  /// older than what is shown.
  private var unsavedChanges = 0

  init(store: SettingsStore, settings: HelperSettings = .init()) {
    self.store = store
    self.settings = settings
  }

  func load() async {
    adopt(await store.settings)
  }

  /// Shows settings read from the file, unless changes made here have yet to reach it.
  func adopt(_ saved: HelperSettings) {
    guard unsavedChanges == 0 else { return }
    settings = saved
  }

  func change(_ change: @escaping @Sendable (inout HelperSettings) -> Void) {
    Task {
      do {
        try await apply(change)
      } catch {
        failure = Failure(savingSettings: error)
      }
    }
  }

  /// - Throws: Why the folders could not be saved, in which case they are not shared.
  func share(_ folders: [String]) async throws {
    try await apply { settings in
      for folder in folders { settings.setProject(folder, isShared: true) }
    }
  }

  func stopSharing(_ folders: Set<String>) {
    change { settings in
      for folder in folders { settings.setProject(folder, isShared: false) }
    }
  }

  func binding<Value: Sendable>(
    _ keyPath: any WritableKeyPath<HelperSettings, Value> & Sendable
  ) -> Binding<Value> {
    Binding {
      self.settings[keyPath: keyPath]
    } set: { value in
      self.change { $0[keyPath: keyPath] = value }
    }
  }

  /// Shows a change at once and saves it, going back to what the file holds if that fails.
  private func apply(_ change: @Sendable (inout HelperSettings) -> Void) async throws {
    change(&settings)
    unsavedChanges += 1
    do {
      try await store.update(change)
    } catch {
      await finishSaving()
      throw error
    }
    await finishSaving()
  }

  private func finishSaving() async {
    unsavedChanges -= 1
    await load()
  }
}
