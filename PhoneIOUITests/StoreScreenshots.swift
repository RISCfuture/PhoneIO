import Foundation
import Testing
import XCUIAutomation
import XCUIPromoKit
import XCUITestKit

/// Captures the stills `promo/storyboard.json` sets as App Store screenshots. `promokit stills`
/// runs it; anywhere else, the test skips.
@MainActor
@Suite(.terminatesApp)
struct `Store screenshots` {
  @Test
  func `captures the stills`() async throws {
    guard ProcessInfo.processInfo.environment[PromoStill.directoryVariable] != nil else {
      try Test.cancel("Only `promokit stills` captures the App Store stills.")
    }

    try await captureCall()
    try await captureSessions()
    try await captureDraft(.drafting, endingWith: "Then go with Postgres.", as: "draft")
    try await captureDraft(.draftingRisky, endingWith: "Merge it and push main.", as: "risky-draft")
  }

  /// Captures a call while the agent and the person talk, before there is an instruction.
  private func captureCall() async throws {
    _ = try await startCall(.conversing, until: "Anything else?")
    try capture("call")
  }

  /// Captures the list of sessions, then the one that is asking about its database.
  private func captureSessions() async throws {
    let home = await ScriptedLaunch.paired()
    await home.session("Website").assertExists()
    try capture("sessions")

    let session = try await home.openSession("Website")
    await session.message.assertExists()
    try capture("session")
  }

  /// Captures a call once the agent has said its piece and the instruction is on screen.
  private func captureDraft(
    _ script: ScriptedLaunch.Call,
    endingWith lastWords: String,
    as name: String
  ) async throws {
    let call = try await startCall(script, until: lastWords)
    await call.draftText.assertExists()
    try capture(name)
  }

  /// Calls about the website, and waits for the conversation to reach its last words.
  private func startCall(
    _ script: ScriptedLaunch.Call,
    until lastWords: String
  ) async throws -> CallScreen {
    let session = try await ScriptedLaunch.paired(call: script).openSession("Website")
    let call = try await session.callAboutThis()
    try #require(await call.caption(containing: lastWords).wait(), "The conversation finishes")
    return call
  }

  private func capture(_ name: String) throws {
    try PromoStill.capture(name, settlingWithin: .seconds(5))
  }
}
