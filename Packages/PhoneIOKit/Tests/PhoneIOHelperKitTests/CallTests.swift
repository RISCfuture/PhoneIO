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
  func `skips a message it doesn’t know and goes on to the next`() async throws {
    let link = PhoneLink()
    await link.receive(#"{"waved":{"_0":true}}"#)
    await link.receive(try PhoneLinkCoding.encode(PhoneMessage.unlocked(true)))
    #expect(await link.messages.first { _ in true } == .unlocked(true))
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
