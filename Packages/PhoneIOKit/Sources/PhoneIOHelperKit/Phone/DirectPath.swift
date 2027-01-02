public import Foundation
import OSLog

/// Publishes the phone link where the person's own devices reach it without a relay.
public protocol DirectPathPublishing: Sendable {
  /// Publishes a loopback port and names where the phone reaches `path` on it.
  ///
  /// - Throws: When there is no publishing it now, as when the person doesn't use what carries it.
  func publish(loopbackPort: Int, path: String) async throws -> URL

  /// Takes back what ``publish(loopbackPort:path:)`` published, if it is still published.
  ///
  /// - Throws: When it may still be published.
  func unpublish(loopbackPort: Int) async throws
}

/// Finds a way for the phone to reach the link without a relay, keeps it while it is wanted, and
/// takes it back when it is not.
public actor DirectPath {
  private static let log = Logger(subsystem: "codes.tim.PhoneIO", category: "direct-path")

  private static let linkPath = "link"
  private static let searchInterval: Duration = .seconds(60)
  private static let checkInterval: Duration = .seconds(600)

  private let publisher: (any DirectPathPublishing)?
  private let settings: SettingsStore?
  private let isWanted: @Sendable () -> Bool
  private let changes = Broadcast<URL?>(nil)

  /// Whether the link was published from here and has not been taken back.
  private var hasPublished = false

  /// Whether the link was withdrawn on request, until the next request to look for it.
  private var isWithdrawn = false

  private var lastChange: Task<Void, Never>?

  /// Where the phone reaches the link directly, as far as the last look found.
  public private(set) var endpoint: URL? {
    didSet { changes.send(endpoint) }
  }

  /// - Parameters:
  ///   - publisher: What carries the link to the phone; `nil` when nothing does.
  ///   - settings: Where the loopback port the link is served on is kept.
  ///   - isWanted: Whether there is a phone to keep the link published for.
  public init(
    publisher: (any DirectPathPublishing)? = nil,
    settings: SettingsStore? = nil,
    isWanted: @escaping @Sendable () -> Bool = { true }
  ) {
    self.publisher = publisher
    self.settings = settings
    self.isWanted = isWanted
  }

  /// The endpoint now and each time it changes.
  nonisolated func updates() -> AsyncStream<URL?> {
    changes.updates()
  }

  /// Looks now, for someone about to use the link.
  ///
  /// - Returns: Where the phone reaches the link directly, if anywhere.
  @discardableResult
  public func refresh() async -> URL? {
    await inTurn { path in
      path.isWithdrawn = false
      await path.publish()
    }
    return endpoint
  }

  /// Takes the link back, and leaves it so until the next ``refresh()``.
  ///
  /// - Throws: When the link may still be published.
  public func withdraw() async throws {
    try await inTurn { path in
      path.isWithdrawn = true
      return await path.unpublish()
    }
    .get()
  }

  /// Takes back what was published from here, blocking the calling thread until that is done or
  /// `patience` runs out. This is for a process about to exit.
  nonisolated public func withdrawBeforeExiting(patience: DispatchTimeInterval = .seconds(10)) {
    let done = DispatchSemaphore(value: 0)
    Task.detached {
      await self.withdrawIfPublished()
      done.signal()
    }
    _ = done.wait(timeout: .now() + patience)
  }

  /// Keeps the link published while it is wanted, until the task is cancelled, looking more often
  /// while there is no direct path.
  func run() async {
    guard publisher != nil else { return }
    await withdrawLeftover()
    while !Task.isCancelled {
      await keepPublished()
      try? await Task.sleep(for: endpoint == nil ? Self.searchInterval : Self.checkInterval)
    }
  }

  /// Takes back a link that an earlier run left published and that is no longer wanted.
  private func withdrawLeftover() async {
    await inTurn { path in
      if !path.isWanted() { _ = await path.unpublish() }
    }
  }

  private func keepPublished() async {
    await inTurn { path in
      if !path.isWithdrawn, path.isWanted() { await path.publish() }
    }
  }

  private func withdrawIfPublished() async {
    await inTurn { path in
      path.isWithdrawn = true
      if path.hasPublished { _ = await path.unpublish() }
    }
  }

  private func publish() async {
    guard let publisher, let port = await settings?.settings.phoneLinkPort else { return }
    endpoint = try? await publisher.publish(loopbackPort: port, path: Self.linkPath)
    if endpoint != nil { hasPublished = true }
  }

  private func unpublish() async -> Result<Void, any Error> {
    guard let publisher, let port = await settings?.settings.phoneLinkPort else {
      return .success(())
    }
    endpoint = nil
    do {
      try await publisher.unpublish(loopbackPort: port)
      hasPublished = false
      return .success(())
    } catch {
      Self.log.error("Couldn’t withdraw the link: \(error.explanation, privacy: .public)")
      return .failure(error)
    }
  }

  /// Makes one change at a time, in the order asked for, so that a slow publication cannot land
  /// after the withdrawal that followed it.
  private func inTurn<Value: Sendable>(
    _ change: @escaping @Sendable (isolated DirectPath) async -> Value
  ) async -> Value {
    let previous = lastChange
    let work = Task {
      await previous?.value
      return await change(self)
    }
    lastChange = Task { _ = await work.value }
    return await work.value
  }
}
