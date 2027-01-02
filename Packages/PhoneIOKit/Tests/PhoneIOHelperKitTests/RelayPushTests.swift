import Foundation
import PhoneIOCore
import Testing

@testable import PhoneIOHelperKit

struct `Ringing through a relay` {
  private static let announcement = CallAnnouncement(call: CallID(), caller: "PhoneIO")
  private static let pushKey = PushConfiguration(
    keyIdentifier: "KEY",
    teamIdentifier: "TEAM",
    appIdentifier: "app",
    isProduction: false
  )

  @Test
  func `rings with its own key once one is imported, and through a relay until then`() {
    var settings = HelperSettings()
    settings.phone = PhoneRegistration(name: "iPhone", pushToken: "abcd")
    #expect(settings.relay == Relay.standard)
    #expect(!settings.canRingPhone)

    settings.phone = CallFixture.phone
    #expect(settings.canRingPhone)

    settings.phone = PhoneRegistration(name: "iPhone", pushToken: "abcd")
    settings.push = Self.pushKey
    #expect(settings.relay == nil)
    #expect(settings.canRingPhone)
  }

  @Test
  func `posts the phone’s grant`() async throws {
    let relay = try await ScriptedRelay(answering: 200)

    try await relay.sender.ring(Self.announcement, phone: CallFixture.phone, handset: .phone)

    let request = try #require(await relay.requests.first)
    #expect(request.url == Relay.standard.appending(path: Relay.ringsPath))
    #expect(
      try RelayCoding.decoder.decode(RelayRing.self, from: try #require(request.httpBody))
        == RelayRing(grant: "sealed", announcement: Self.announcement)
    )
  }

  @Test
  func `drops a grant the relay no longer honors, and keeps the phone`() async throws {
    let relay = try await ScriptedRelay(answering: 401)

    await #expect(throws: PushError.notRegistered) {
      try await relay.sender.ring(Self.announcement, phone: CallFixture.phone, handset: .phone)
    }

    let phone = await relay.settings.settings.phone
    #expect(phone == CallFixture.phone.with(grant: nil))
  }

  @Test
  func `forgets the tokens of a phone Apple no longer serves`() async throws {
    let relay = try await ScriptedRelay(answering: 410)

    await #expect(throws: PushError.phoneGone) {
      try await relay.sender.ring(Self.announcement, phone: CallFixture.phone, handset: .phone)
    }

    #expect(await relay.settings.settings.phone?.takesCalls == false)
  }

  @Test
  func `asks a phone that registers without a grant to get one, and keeps a grant it holds`()
    async throws
  {
    let fixture = try await CallFixture()
    let newcomer = PhoneRegistration(name: "iPhone", pushToken: "ef01").withholdingTokens

    await fixture.phoneSends(.registered(newcomer))
    #expect(await fixture.nextMessage() == .relay(Relay.standard))

    try await fixture.settings.update { $0.phone = CallFixture.phone }
    await fixture.phoneSends(.registered(CallFixture.phone.with(grant: nil)))
    #expect(await fixture.settings.settings.phone == CallFixture.phone)
  }

  @Test
  func `has the phone replace a grant that has aged, while it can still be used`() async throws {
    let fixture = try await CallFixture()
    let aged = RelayGrant(
      sealed: "aged",
      expires: .now.addingTimeInterval(RelayGrant.lifetime * 3 / 4)
    )

    await fixture.phoneSends(.registered(CallFixture.phone.with(grant: aged)))

    #expect(await fixture.nextMessage() == .relay(Relay.standard))
    #expect(await fixture.settings.settings.canRingPhone)
  }

  @Test
  func `holds the phone’s push tokens only while it rings with its own key`() async throws {
    let fixture = try await CallFixture()
    let phone = PhoneRegistration(name: "iPhone", pushToken: "abcd", alertToken: "ef01")

    try await fixture.settings.update { $0.push = Self.pushKey }
    await fixture.phoneSends(.registered(phone.withholdingTokens))
    #expect(await fixture.nextMessage() == .tokensNeeded)
    #expect(await !fixture.settings.settings.canRingPhone)

    await fixture.phoneSends(.registered(phone), .registered(phone.withholdingTokens))
    #expect(await fixture.settings.settings.phone == phone)
    #expect(await fixture.settings.settings.canRingPhone)

    try await fixture.settings.update { $0.ring(through: RelayChoice(address: nil)) }
    #expect(await fixture.settings.settings.phone == phone.withholdingTokens)

    await fixture.phoneSends(.registered(phone))
    #expect(await fixture.settings.settings.phone == phone.withholdingTokens)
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

  init(answering status: Int) async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    settings = SettingsStore(paths: HelperPaths(directory: directory))
    try await settings.update { $0.phone = CallFixture.phone }
    sender = RelayPushSender(settings: settings) { [recorder] request in
      await recorder.record(request)
      let response = HTTPURLResponse(
        url: try #require(request.url),
        statusCode: status,
        httpVersion: nil,
        headerFields: nil
      )
      return (Data(), try #require(response))
    }
  }

  private actor Recorder {
    private(set) var requests: [URLRequest] = []

    func record(_ request: URLRequest) {
      requests.append(request)
    }
  }
}
