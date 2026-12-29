import Testing
import XCUIAutomation
import XCUITestKit

@MainActor
@Suite(.terminatesApp)
struct `Calling the agent` {
  @Test
  func `reads a waiting session and calls about it`() async throws {
    let home = await ScriptedLaunch.paired()
    await home.session("Server").assertExists()

    let session = try await home.openSession("Website")
    #expect(session.message.label.contains("Postgres"))

    let call = try await session.callAboutThis()
    await call.subject.assertExists()
  }

  @Test(arguments: [ScriptedLaunch.Call.drafting, .draftingRisky])
  func `shows the drafted instruction and sends it`(_ script: ScriptedLaunch.Call) async throws {
    let session = try await ScriptedLaunch.paired(call: script).openSession("Website")
    let call = try await session.callAboutThis()
    await call.draftText.assertExists()
    #expect(!call.sentConfirmation.exists)

    try await call.sendDraft()
    await call.sentConfirmation.assertExists()
    #expect(call.subject.label.contains("Weather"))
    #expect(call.sentConfirmation.label.contains("Website"))

    _ = try await call.hangUp(returningTo: SessionScreen.self)
  }

  @Test
  func `keeps a newer draft unsent and drops it once it is withdrawn`() async throws {
    let session = try await ScriptedLaunch.paired(call: .redrafting).openSession("Website")
    let call = try await session.callAboutThis()

    try await call.sendDraft()
    #expect(await call.draftText.waitFor(NSPredicate(format: "label CONTAINS 'SQLite'")))
    #expect(!call.sentConfirmation.exists)

    try await call.sendDraft()
    await call.draftText.assertHidden()
  }

  @Test
  func `says an instruction was not sent and sends it on the next try`() async throws {
    let session =
      try await ScriptedLaunch
      .paired(call: .draftingRisky, authentication: .failsOnce)
      .openSession("Website")
    let call = try await session.callAboutThis()

    try await call.sendDraft()
    await call.notSentExplanation.assertExists()
    #expect(call.sendButton.isEnabled)

    try await call.sendDraft()
    await call.sentConfirmation.assertExists()
  }

  @Test
  func `sends an instruction once a dropped connection is back`() async throws {
    let session = try await ScriptedLaunch.paired(call: .dropping).openSession("Website")
    let call = try await session.callAboutThis()

    try await call.sendDraft()
    await call.notSentExplanation.assertExists()

    try await call.sendDraftUntilSent()
    await call.sentConfirmation.assertExists()
  }

  @Test
  func `sends a long instruction from the sheet that shows all of it`() async throws {
    let session = try await ScriptedLaunch.paired(call: .draftingLong).openSession("Website")
    let call = try await session.callAboutThis()

    let review = try await call.reviewDraft()
    #expect(review.text.label.contains("settings page"))
    try await review.sendDraft()

    await call.sentConfirmation.assertExists()
    await review.text.assertHidden()
  }

  @Test
  func `shows the last seen sessions and can’t call while the Mac is out of reach`() async {
    let home = await ScriptedLaunch.paired(mac: .lost)
    await home.lastSeenHeading.assertExists()
    await home.tryAgainButton.assertExists()
    #expect(home.session("Website").label.contains("Was waiting"))
    await home.callUnavailableReason.assertExists()
    #expect(!home.callButton.isEnabled)
  }
}
