import Foundation
import Hummingbird
import NIOCore
import PhoneIOCore
import PhoneIORelayKit
import Synchronization
import Testing

@testable import PhoneIOHelperKit

struct `Reaching the helper through a relay` {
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
    let application = server.application(listeningAt: .hostname("127.0.0.1", port: 0)) { channel in
      if let number = channel.localAddress?.port { port.yield(number) }
    }
    let relay = Task { try await application.runService() }
    defer { relay.cancel() }
    let number = try #require(await ports.first { _ in true })
    try await body(try #require(URL(string: "http://127.0.0.1:\(number)")))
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
      let phone = PhoneRelayLink(relay: relay, secret: LinkSecret(token: PairedSecrets.token))
      phone.open()
      defer { phone.close() }
      let registration = PhoneMessage.registered(PhoneRegistration(name: "iPhone", pushToken: nil))
      let sessions = HelperMessage.sessions([.waiting(withAnswerOf: 200_000)])

      try await within(patience) {
        try await phone.establish()
        try await phone.send(PhoneLinkCoding.encode(registration))
        #expect(await link.arrivals.first { _ in true }?.message == registration)

        await link.send(sessions)
        let answer = try PhoneLinkCoding.decode(HelperMessage.self, from: try await phone.receive())
        #expect(answer == sessions)
      }
    }
  }

  @Test
  func `moves to the new pairing's place at the relay after the phone is paired afresh`()
    async throws
  {
    try await Self.withRelay { relay in
      let secrets = PairedSecrets()
      let settings = try await Self.settings(ringingThrough: relay)
      try await settings.update { $0.phone = PhoneRegistration(name: "iPhone", pushToken: nil) }
      let helper = Task {
        await RelayLinkServer(link: PhoneLink(), secrets: secrets, settings: settings).run()
      }
      defer { helper.cancel() }

      try await within(patience) {
        let former = PhoneRelayLink(relay: relay, secret: LinkSecret(token: PairedSecrets.token))
        former.open()
        try await former.establish()
        former.close()

        secrets.write("another-pairing-token", for: .pairingToken)
        try await settings.update { $0.phone = nil }

        let phone = PhoneRelayLink(relay: relay, secret: LinkSecret(token: "another-pairing-token"))
        phone.open()
        defer { phone.close() }
        try await phone.establish()
      }
    }
  }

  @Test
  func `cuts long answers down to their endings so the session list fits in one relay message`()
    throws
  {
    let sessions = Array(repeating: SessionSummary.waiting(withAnswerOf: 200_000), count: 3)
      .fittingThePhoneLink

    #expect(try PhoneLinkCoding.encode(HelperMessage.sessions(sessions)).utf8.count < 256 << 10)
    #expect(sessions.allSatisfy { $0.finishedTurn?.answer.hasSuffix("aaa") == true })
  }
}

struct `Reaching the helper directly` {
  @Test
  func `carries a long message from the phone to the helper, and one back`() async throws {
    let link = PhoneLink()
    let (ports, port) = AsyncStream.makeStream(of: Int.self)
    let helper = Task {
      try await PhoneLinkServer(link: link, secrets: PairedSecrets(), port: 0).run { channel in
        if let number = channel.localAddress?.port { port.yield(number) }
      }
    }
    defer { helper.cancel() }
    let number = try #require(await ports.first { _ in true })
    var request = URLRequest(url: try #require(URL(string: "ws://127.0.0.1:\(number)/link")))
    request.setValue("Bearer \(PairedSecrets.token)", forHTTPHeaderField: "Authorization")
    let phone = URLSession.shared.webSocketTask(with: request)
    phone.resume()
    defer { phone.cancel(with: .goingAway, reason: nil) }
    let offer = PhoneMessage.offered(CallID(), sdp: String(repeating: "a", count: 200_000))
    let sessions = HelperMessage.sessions([.waiting(withAnswerOf: 200_000)])

    try await within(patience) {
      try await phone.send(.string(PhoneLinkCoding.encode(offer)))
      #expect(await link.arrivals.first { _ in true }?.message == offer)

      await link.send(sessions)
      guard case .string(let text) = try await phone.receive() else {
        Issue.record("The helper sent something other than text.")
        return
      }
      #expect(try PhoneLinkCoding.decode(HelperMessage.self, from: text) == sessions)
    }
  }
}

private let patience: Duration = .seconds(10)

/// Fails the test if `work` takes longer than `limit`.
private func within(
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

extension SessionSummary {
  /// A session that ended its turn with an answer of `length` characters.
  fileprivate static func waiting(withAnswerOf length: Int) -> Self {
    Self(
      key: SessionKey(product: .claudeCode, id: "1"),
      workingDirectory: "/",
      status: .waiting,
      finishedTurn: FinishedTurn(
        id: "1",
        answer: String(repeating: "a", count: length),
        endedAt: Date(timeIntervalSince1970: 1_800_000_000)
      )
    )
  }
}

private final class PairedSecrets: SecretStore {
  static let token = "the-pairing-token"

  private let token = Mutex(PairedSecrets.token)

  func read(_ secret: Secret) -> String? {
    secret == .pairingToken ? token.withLock(\.self) : nil
  }

  func write(_ value: String, for _: Secret) { token.withLock { $0 = value } }

  func remove(_: Secret) {}
}

private struct NoPushes: ApplePushing {
  func ring(
    _: CallAnnouncement,
    token _: String,
    environment _: PushEnvironment,
    device _: PushDevice
  ) {}
  func notify(_: RelayNotice, token _: String, environment _: PushEnvironment) {}
}
