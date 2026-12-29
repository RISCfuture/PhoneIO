public import Foundation

/// Publishes the phone link where the person's own devices reach it without a relay.
public protocol DirectPathPublishing: Sendable {
  /// Publishes a loopback port and names where the phone reaches `path` on it.
  ///
  /// - Throws: When there is no publishing it now, as when the person doesn't use what carries it.
  func publish(loopbackPort: Int, path: String) async throws -> URL
}

/// Finds a way for the phone to reach the link without a relay, and keeps looking for one.
public actor DirectPath {
  private static let linkPath = "link"
  private static let searchInterval: Duration = .seconds(60)
  private static let checkInterval: Duration = .seconds(600)

  private let publisher: (any DirectPathPublishing)?
  private let settings: SettingsStore?
  private let changes = Broadcast<URL?>(nil)

  /// Where the phone reaches the link directly, as far as the last look found.
  public private(set) var endpoint: URL? {
    didSet { changes.send(endpoint) }
  }

  /// - Parameters:
  ///   - publisher: What carries the link to the phone; `nil` when nothing does.
  ///   - settings: Where the loopback port the link is served on is kept.
  public init(publisher: (any DirectPathPublishing)? = nil, settings: SettingsStore? = nil) {
    self.publisher = publisher
    self.settings = settings
  }

  /// The endpoint now and each time it changes.
  nonisolated func updates() -> AsyncStream<URL?> {
    changes.updates()
  }

  /// Looks now.
  ///
  /// - Returns: Where the phone reaches the link directly, if anywhere.
  @discardableResult
  public func refresh() async -> URL? {
    guard let publisher, let port = await settings?.settings.phoneLinkPort else { return nil }
    endpoint = try? await publisher.publish(loopbackPort: port, path: Self.linkPath)
    return endpoint
  }

  /// Keeps looking until the task is cancelled, more often while there is no direct path.
  func run() async {
    guard publisher != nil else { return }
    while !Task.isCancelled {
      await refresh()
      try? await Task.sleep(for: endpoint == nil ? Self.searchInterval : Self.checkInterval)
    }
  }
}
