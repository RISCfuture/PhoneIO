import Foundation
import Hummingbird
import HummingbirdWebSocket
import NIOCore
import PhoneIOCore
import PhoneIORelayKit
import Testing

@testable import PhoneIOHelperKit

struct `Reaching the helper through a relay` {
  private static let token = "the-pairing-token"
  private static let patience: Duration = .seconds(10)

  private static func settings(ringingThrough relay: URL) async throws -> SettingsStore {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let settings = SettingsStore(paths: HelperPaths(directory: directory))
    try await settings.update { $0.relayAddress = relay }
    return settings
  }

  /// Runs a relay on a port of its own for as long as `body` takes.
  private static func withRelay(_ body: @Sendable (URL) async throws -> Void) async throws {
    let server = RelayServer(
      sealer: GrantSealer(key: Data(repeating: 1, count: GrantSealer.keyByteCount)),
      apple: NoPushes()
    )
    let (ports, port) = AsyncStream.makeStream(of: Int.self)
    let application = Application(
      router: server.router(),
      server: .http1WebSocketUpgrade(webSocketRouter: server.linkRouter()),
      configuration: .init(address: .hostname("127.0.0.1", port: 0)),
      onServerRunning: { channel in
        if let number = channel.localAddress?.port { port.yield(number) }
      }
    )
    let relay = Task { try await application.runService() }
    defer { relay.cancel() }
    let number = try #require(await ports.first { _ in true })
    try await body(try #require(URL(string: "http://127.0.0.1:\(number)")))
  }

  /// Fails the test if `work` takes longer than `limit`.
  private static func within(
    _ limit: Duration,
    _ work: @escaping @Sendable () async throws -> Void
  ) async throws {
    try await withThrowingTaskGroup(of: Void.self) { group in
      group.addTask { try await work() }
      group.addTask {
        try await Task.sleep(for: limit)
        Issue.record("The link took longer than \(limit).")
      }
      try await group.next()
      group.cancelAll()
    }
  }

  @Test
  func `carries the phone link between a helper and a phone that both wait at the relay`()
    async throws
  {
    try await Self.withRelay { relay in
      let link = PhoneLink()
      let helper = Task {
        await RelayLinkServer(
          link: link,
          secrets: PairedSecrets(),
          settings: try Self.settings(ringingThrough: relay)
        ).run()
      }
      defer { helper.cancel() }
      let phone = PhoneRelayLink(relay: relay, secret: LinkSecret(token: Self.token))
      phone.open()
      defer { phone.close() }
      let registration = PhoneMessage.registered(PhoneRegistration(name: "iPhone", pushToken: nil))

      try await Self.within(Self.patience) {
        try await phone.establish()
        try await phone.send(PhoneLinkCoding.encode(registration))
        #expect(await link.messages.first { _ in true } == registration)

        await link.send(.sessions([]))
        let answer = try PhoneLinkCoding.decode(HelperMessage.self, from: try await phone.receive())
        #expect(answer == .sessions([]))
      }
    }
  }
}

private struct PairedSecrets: SecretStore {
  func read(_ secret: Secret) -> String? { secret == .pairingToken ? "the-pairing-token" : nil }
  func write(_: String, for _: Secret) {}
  func remove(_: Secret) {}
}

private struct NoPushes: ApplePushing {
  func ring(_: CallAnnouncement, token _: String, environment _: PushEnvironment) {}
  func notify(_: RelayNotice, token _: String, environment _: PushEnvironment) {}
}
