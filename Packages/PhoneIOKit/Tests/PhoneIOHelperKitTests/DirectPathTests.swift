import Foundation
import Synchronization
import Testing

@testable import PhoneIOHelperKit

struct `Publishing the phone link through Tailscale` {
  private static let port = 47_211

  private static func settings() -> SettingsStore {
    SettingsStore(
      paths: HelperPaths(
        directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
      )
    )
  }
  @Test(arguments: [
    ("http://127.0.0.1:47211", true),
    ("http://127.0.0.1:3000", false)
  ])
  func `stops serving its port only when what is served there is the phone link`(
    proxied: String,
    isStopped: Bool
  ) async throws {
    let tailscale = try StubTailscale(serving: proxied)
    defer { tailscale.remove() }

    try await Tailscale(executable: tailscale.executable).unpublish(loopbackPort: Self.port)

    #expect(try tailscale.commands.contains("serve --https=8443 off") == isStopped)
  }

  @Test
  func `has nothing to stop without a tailscale command`() async throws {
    try await Tailscale(executable: nil).unpublish(loopbackPort: Self.port)
  }

  @Test
  func `publishes while a phone is wanted and withdraws on request`() async throws {
    let publisher = RecordingPublisher()
    let path = DirectPath(publisher: publisher, settings: Self.settings())

    await path.refresh()
    #expect(await path.endpoint != nil)

    try await path.withdraw()
    #expect(await path.endpoint == nil)
    #expect(publisher.events == ["publish", "unpublish"])
  }

  @Test
  func `takes back a leftover link, and publishes none, when no phone is paired`() async throws {
    let publisher = RecordingPublisher()
    let path = DirectPath(publisher: publisher, settings: Self.settings()) { false }

    let running = Task { await path.run() }
    while publisher.events.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
    running.cancel()
    await running.value

    #expect(publisher.events == ["unpublish"])
  }

  @Test
  @MainActor
  func `withdraws before exiting only what it published`() async {
    let publisher = RecordingPublisher()
    let path = DirectPath(publisher: publisher, settings: Self.settings())

    path.withdrawBeforeExiting()
    #expect(publisher.events.isEmpty)

    await path.refresh()
    path.withdrawBeforeExiting()
    #expect(publisher.events == ["publish", "unpublish"])
  }
}

private final class RecordingPublisher: DirectPathPublishing {
  private let recorded = Mutex<[String]>([])

  var events: [String] { recorded.withLock { $0 } }

  func publish(loopbackPort _: Int, path: String) throws -> URL {
    recorded.withLock { $0.append("publish") }
    return try #require(URL(string: "wss://mac.example.test/\(path)"))
  }

  func unpublish(loopbackPort _: Int) {
    recorded.withLock { $0.append("unpublish") }
  }
}

/// A script that stands in for `tailscale`: it records its arguments and reports one served port.
private struct StubTailscale {
  private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

  var executable: URL { folder.appending(path: "tailscale") }
  private var log: URL { folder.appending(path: "commands") }

  var commands: [String] {
    get throws {
      try String(contentsOf: log, encoding: .utf8).split(separator: "\n").map(String.init)
    }
  }

  init(serving proxy: String) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let status =
      #"{"Web":{"mac.example.test:8443":{"Handlers":{"/":{"Proxy":"\#(proxy)"}}}}}"#
    try """
    #!/bin/sh
    echo "$*" >> '\(log.path)'
    [ "$2" = status ] && echo '\(status)'
    exit 0
    """
    .write(to: executable, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
  }

  func remove() {
    try? FileManager.default.removeItem(at: folder)
  }
}
