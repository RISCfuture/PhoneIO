import Foundation
import GitHubUpdateChecker
import Observation
import PhoneIOHelperKit

/// One update on its way from GitHub into place of the running app.
@Observable
final class UpdateInstallation {
  private(set) var phase = Phase.downloading(fraction: 0)

  private let asset: GitHubAsset
  private let downloader = UpdateDownloader()

  /// Where the download is kept until the update is over.
  private let folder = FileManager.default.temporaryDirectory.appending(
    path: UUID().uuidString,
    directoryHint: .isDirectory
  )

  @ObservationIgnored private var downloading: Task<Void, Never>?

  /// - Parameter asset: The disk image that carries the update.
  init(of asset: GitHubAsset) {
    self.asset = asset
  }

  /// Puts a checked update in place of the app, asking for an administrator's password when the
  /// person may not replace it themselves.
  private static func replace(_ app: URL, with update: URL) throws {
    if PrivilegeEscalation.requiresElevation(for: app) {
      try PrivilegeEscalation.copyWithElevatedPrivileges(from: update, to: app)
    } else {
      try UpdateInstaller.swap(update, for: app)
    }
  }

  /// Downloads the disk image, and waits for the person to install it.
  func download() {
    downloading = Task {
      do {
        phase = .downloaded(try await downloadedImage())
      } catch {
        if !Task.isCancelled { phase = .failed(Failure(error)) }
      }
    }
  }

  /// Replaces the running app with the downloaded one, if the same developer signed both.
  ///
  /// Declining to give a password leaves the download ready to install.
  func install() async {
    guard case .downloaded(let image) = phase else { return }
    phase = .installing
    do {
      let installer = UpdateInstaller(
        app: Bundle.main.bundleURL,
        signature: try .matchingRunningApp()
      )
      try await installer.install(from: image) { try await Self.replace($1, with: $0) }
      phase = .installed
    } catch AuthorizationError.denied {
      phase = .downloaded(image)
      return
    } catch {
      phase = .failed(Failure(error))
    }
    deleteDownload()
  }

  /// Stops the download if it is still running, and deletes what it left.
  func discard() {
    downloading?.cancel()
    Task {
      await downloader.cancelDownload()
      deleteDownload()
    }
  }

  private func downloadedImage() async throws -> URL {
    let (progress, image) = try await downloader.download(asset: asset, to: folder)
    for try await step in progress {
      phase = .downloading(fraction: step.fractionCompleted)
    }
    try Task.checkCancellation()
    try Quarantine.mark(image)
    return image
  }

  private func deleteDownload() {
    try? FileManager.default.removeItem(at: folder)
  }

  /// How far along an update is.
  enum Phase: Equatable {
    case downloading(fraction: Double)

    /// The disk image is on the Mac, unopened.
    case downloaded(URL)
    case installing

    /// The new version is in place, and runs once the app starts again.
    case installed
    case failed(Failure)
  }
}
