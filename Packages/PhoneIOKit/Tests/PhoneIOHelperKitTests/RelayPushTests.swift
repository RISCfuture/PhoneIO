import Foundation
import PhoneIOCore
import Testing

@testable import PhoneIOHelperKit

struct `Ringing through a relay` {
  private static let announcement = CallAnnouncement(call: CallID(), caller: "PhoneIO")

  @Test
  func `rings with its own key once one is imported, and through a relay until then`() {
    var settings = HelperSettings()
    settings.phone = PhoneRegistration(name: "iPhone", pushToken: "abcd")
    #expect(settings.relay == Relay.standard)
    #expect(!settings.canRingPhone)

    settings.phone = CallFixture.phone
    #expect(settings.canRingPhone)

    settings.phone = PhoneRegistration(name: "iPhone", pushToken: "abcd")
    settings.push = PushConfiguration(
      keyIdentifier: "KEY",
      teamIdentifier: "TEAM",
      appIdentifier: "app",
      isProduction: false
    )
    #expect(settings.relay == nil)
    #expect(settings.canRingPhone)
  }

  @Test
  func `posts the phone’s grant, and keeps the fresh one the relay hands back`() async throws {
    let fresh = RelayGrant(sealed: "fresh", expires: Date(timeIntervalSince1970: 2_000_000_000))
    let relay = try await ScriptedRelay(answering: 200, with: RelayReceipt(renewedGrant: fresh))

    try await relay.sender.ring(Self.announcement, phone: CallFixture.phone)

    let request = try #require(await relay.requests.first)
    #expect(request.url == Relay.standard.appending(path: Relay.ringsPath))
    #expect(
      try RelayCoding.decoder.decode(RelayRing.self, from: try #require(request.httpBody))
        == RelayRing(grant: "sealed", announcement: Self.announcement)
    )
    #expect(await relay.settings.settings.phone?.relayGrant == fresh)
  }

  @Test
  func `drops a grant the relay no longer honors, and keeps the phone`() async throws {
    let relay = try await ScriptedRelay(answering: 401)

    await #expect(throws: PushError.notRegisteredWithRelay) {
      try await relay.sender.ring(Self.announcement, phone: CallFixture.phone)
    }

    let phone = await relay.settings.settings.phone
    #expect(phone == PhoneRegistration(name: "iPhone", pushToken: "abcd"))
  }

  @Test
  func `forgets the tokens of a phone Apple no longer serves`() async throws {
    let relay = try await ScriptedRelay(answering: 410)

    await #expect(throws: PushError.phoneGone) {
      try await relay.sender.ring(Self.announcement, phone: CallFixture.phone)
    }

    #expect(await relay.settings.settings.phone?.pushToken == nil)
  }

  @Test
  func `asks a phone that registers without a grant to get one, and keeps a grant it holds`()
    async throws
  {
    let fixture = try await CallFixture()
    let newcomer = PhoneRegistration(name: "iPhone", pushToken: "ef01")

    await fixture.phoneSends(.registered(newcomer))
    #expect(await fixture.nextMessage() == .relay(Relay.standard))

    try await fixture.settings.update { $0.phone = CallFixture.phone }
    await fixture.phoneSends(.registered(PhoneRegistration(name: "iPhone", pushToken: "abcd")))
    #expect(await fixture.settings.settings.phone == CallFixture.phone)
  }
}

/// A relay sender whose relay gives one scripted answer, with the settings it keeps the phone in.
private struct ScriptedRelay {
  let settings: SettingsStore
  let sender: RelayPushSender
  private let recorder = Recorder()

  var requests: [URLRequest] {
    get async { await recorder.requests }
  }

  init(answering status: Int, with body: (some Encodable)? = RelayReceipt?.none) async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    settings = SettingsStore(paths: HelperPaths(directory: directory))
    try await settings.update { $0.phone = CallFixture.phone }
    let data = try body.map { try RelayCoding.encoder.encode($0) } ?? Data()
    sender = RelayPushSender(settings: settings) { [recorder] request in
      await recorder.record(request)
      let response = HTTPURLResponse(
        url: try #require(request.url),
        statusCode: status,
        httpVersion: nil,
        headerFields: nil
      )
      return (data, try #require(response))
    }
  }

  private actor Recorder {
    private(set) var requests: [URLRequest] = []

    func record(_ request: URLRequest) {
      requests.append(request)
    }
  }
}
