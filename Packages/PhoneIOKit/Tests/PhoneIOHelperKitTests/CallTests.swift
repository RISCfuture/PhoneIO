import Foundation
import PhoneIOCore
import Testing

@testable import PhoneIOHelperKit

struct `Calling the phone` {
  @Test
  func `starts the voice session only once the call is answered and the phone has made its offer`()
    async throws
  {
    let fixture = try await CallFixture()
    let call = try await fixture.coordinator.ring()
    #expect(await fixture.push.announcements.map(\.call) == [call])

    await fixture.phoneSends(.offered(call, sdp: "offer"))
    #expect(await fixture.voice.offers.isEmpty)

    await fixture.phoneSends(.answered(call))
    #expect(await fixture.nextMessage() == .connected(call, sdp: "answer to offer"))
  }

  @Test
  func `connects a call the person starts from the phone without a push`() async throws {
    let fixture = try await CallFixture()
    let call = CallID()

    await fixture.phoneSends(.callRequested(call), .offered(call, sdp: "offer"))

    #expect(await fixture.nextMessage() == .connected(call, sdp: "answer to offer"))
    #expect(await fixture.push.announcements.isEmpty)
  }

  @Test
  func `carries the audio of a call taken on the watch, both ways and to the watch alone`()
    async throws
  {
    let fixture = try await CallFixture()
    let call = CallID()
    let second = Data((0..<Int(CallAudio.sampleRate)).flatMap { _ in [UInt8(0), 64] })
    var toWatch = await fixture.link.connect(as: .watch).outgoing.makeAsyncIterator()

    await fixture.coordinator.handle(.callRequested(call), from: .watch)
    await fixture.coordinator.handle(.joined(call), from: .watch)
    #expect(await toWatch.next() == .carrying(call))
    let voice = try #require(await fixture.voice.sessions.first)

    voice.speak(second)
    guard case let .voiced(voicedCall, packets) = await toWatch.next() else {
      Issue.record("The watch was sent no audio")
      return
    }
    #expect(voicedCall == call)
    #expect(packets.count > 40)

    await fixture.coordinator.handle(.spoke(call, packets), from: .watch)
    let heard = try #require(await voice.heard.first { _ in true })
    #expect(heard.count > second.count * 3 / 4)
    #expect(heard.count <= second.count)

    await fixture.coordinator.handle(.ended(call, .hungUp), from: .watch)
    #expect(await fixture.messages(through: .carrying(call)) == [.carrying(call)])
  }

  @Test
  func `rings the watch too while the phone is locked, and stops the phone when the watch answers`()
    async throws
  {
    let fixture = try await CallFixture()
    try await fixture.settings.update { $0.watch = CallFixture.phone }

    let call = try await fixture.coordinator.ring()
    #expect(await fixture.push.rung == [.phone, .watch])

    await fixture.coordinator.handle(.answered(call), from: .watch)
    #expect(await fixture.nextMessage() == .cancelled(call, .answeredElsewhere))
  }

  @Test
  func `leaves the watch alone while the phone is unlocked`() async throws {
    let fixture = try await CallFixture()
    try await fixture.settings.update { $0.watch = CallFixture.phone }
    await fixture.phoneSends(.unlocked(true))

    _ = try await fixture.coordinator.ring()

    #expect(await fixture.push.rung == [.phone])
  }

  @Test
  func `keeps the phone ringing when the watch can’t, until the call is declined on the watch`()
    async throws
  {
    let fixture = try await CallFixture()
    try await fixture.settings.update { $0.watch = CallFixture.phone }
    let call = try await fixture.coordinator.ring()

    await fixture.coordinator.handle(.ended(call, .filtered), from: .watch)
    #expect(await fixture.coordinator.latestRecord?.outcome == nil)

    await fixture.coordinator.handle(.ended(call, .declined), from: .watch)
    #expect(await fixture.nextMessage() == .cancelled(call, .declinedElsewhere))
    #expect(await fixture.coordinator.latestRecord?.outcome == .ended(.declined))
  }

  @Test
  func `skips a message it doesn’t know and goes on to the next`() async throws {
    let link = PhoneLink()
    await link.receive(#"{"waved":{"_0":true}}"#)
    await link.receive(try PhoneLinkCoding.encode(PhoneMessage.unlocked(true)))
    #expect(await link.arrivals.first { _ in true }?.message == .unlocked(true))
  }

  @Test
  func `tells the phone to stop ringing when nobody answers`() async throws {
    let fixture = try await CallFixture(ring: .milliseconds(50))
    let call = try await fixture.coordinator.ring()

    #expect(await fixture.nextMessage() == .cancelled(call, .unanswered))
    #expect(await fixture.coordinator.latestRecord?.outcome == .cancelled(.unanswered))
  }

  @Test
  func `counts only a ring for an absent person as one their return calls off`() async throws {
    let fixture = try await CallFixture()
    let session = SessionKey(product: .codex, id: "thread")

    let requested = try await fixture.coordinator.ring(about: session)
    #expect(await fixture.coordinator.ringingAbout == nil)
    await fixture.phoneSends(.ended(requested, .declined))

    _ = try await fixture.coordinator.ring(about: session, isRequested: false)
    #expect(await fixture.coordinator.ringingAbout == session)
  }

  @Test
  func `reports a call from its ring to its end`() async throws {
    let fixture = try await CallFixture()
    var phases = fixture.coordinator.phases().makeAsyncIterator()
    #expect(await phases.next() == .idle)

    let call = try await fixture.coordinator.ring()
    #expect(await phases.next() == .ringing(about: nil))
    await fixture.phoneSends(.answered(call))
    #expect(await phases.next() == .underWay(about: nil))
    await fixture.phoneSends(.ended(call, .hungUp))
    #expect(await phases.next() == .idle)
  }

  @Test
  func `stops placing calls once the day’s calls have cost the daily limit`() async throws {
    let fixture = try await CallFixture()
    var hourOfVoice = CallRecord.Usage()
    hourOfVoice.count(.billed(seconds: 3_600))
    #expect(SpendingPolicy().cost(of: hourOfVoice) == 3)

    await fixture.ledger.record(hourOfVoice)
    try await fixture.coordinator.ring()
    await fixture.phoneSends(
      .ended(try #require(await fixture.coordinator.latestRecord).id, .declined)
    )

    await fixture.ledger.record(hourOfVoice)
    await #expect(throws: CallError.spendingLimitReached) { try await fixture.coordinator.ring() }
  }

  @Test
  func `refuses a second call while one is under way`() async throws {
    let fixture = try await CallFixture()
    try await fixture.coordinator.ring()

    await #expect(throws: CallError.callInProgress) { try await fixture.coordinator.ring() }
    #expect(await fixture.coordinator.obstacle == .callInProgress)

    let second = CallID()
    await fixture.phoneSends(.callRequested(second))
    #expect(await fixture.nextMessage() == .cancelled(second, .busy))
  }

  @Test
  func `keeps what each side said and ends the call when the voice session closes`() async throws {
    let fixture = try await CallFixture()
    let call = CallID()
    await fixture.phoneSends(.callRequested(call), .offered(call, sdp: "offer"))
    _ = await fixture.nextMessage()
    let session = try #require(await fixture.voice.sessions.first)

    session.emit(.said("Can you "))
    session.emit(.said("hear me?"))
    session.emit(.heard("Yes."))
    await session.close()

    #expect(await fixture.nextMessage() == .cancelled(call, .voiceEnded))
    let record = try #require(await fixture.coordinator.latestRecord)
    #expect(record.transcript.map(\.text) == ["Can you hear me?", "Yes."])
    #expect(record.transcript.map(\.speaker) == [.agent, .person])
  }

  @Test
  func `closes the voice session when the person hangs up`() async throws {
    let fixture = try await CallFixture()
    let call = CallID()
    await fixture.phoneSends(.callRequested(call), .offered(call, sdp: "offer"))
    _ = await fixture.nextMessage()
    let session = try #require(await fixture.voice.sessions.first)

    await fixture.phoneSends(.ended(call, .hungUp))

    #expect(await !session.events.contains { _ in true })
    #expect(await fixture.coordinator.latestRecord?.outcome == .ended(.hungUp))
  }
}
