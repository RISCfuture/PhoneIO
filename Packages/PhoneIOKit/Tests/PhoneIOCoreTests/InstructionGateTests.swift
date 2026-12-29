import Foundation
import Testing

@testable import PhoneIOCore

struct `Releasing a drafted instruction` {
  private func unlockedGate() -> InstructionGate {
    var gate = InstructionGate()
    gate.isPhoneUnlocked = true
    return gate
  }

  /// Drafts an instruction and has the voice read it out, as a call does before asking.
  @discardableResult
  private func readOut(_ text: String, through gate: inout InstructionGate) -> InstructionDraft {
    let draft = gate.propose(text)
    gate.hearVoice("Here’s the instruction. \(text) Shall I send it?")
    return draft
  }

  @Test(arguments: ["Yes.", "Yep, send it", "That’s right, go ahead", "OK, do it"])
  func `sends on a plain spoken yes`(_ speech: String) {
    var gate = unlockedGate()
    let draft = readOut("Use Postgres for the sessions table.", through: &gate)
    gate.hear(speech)

    #expect(gate.decideOnSpokenYes() == .send(draft))
  }

  @Test
  func `does not count a yes said before the voice has read the draft out`() {
    var gate = unlockedGate()
    let draft = gate.propose("Export greet(name) from the package index.")
    gate.hear("Yes, send it.")
    gate.hearVoice("I’ll pass that along.")
    #expect(gate.decideOnSpokenYes() == .refused(.notReadOut))

    gate.hearVoice(" Here’s the instruction. Export greet of name from the package index.")
    #expect(gate.decideOnSpokenYes() == .refused(.noPlainYes))

    gate.hear("Yes.")
    #expect(gate.decideOnSpokenYes() == .send(draft))
  }

  @Test(arguments: [
    "", "No, wait.", "Yes, but use MySQL instead", "Not right", "Hmm, what about SQLite?"
  ])
  func `holds back when the person did not plainly say yes`(_ speech: String) {
    var gate = unlockedGate()
    readOut("Use Postgres for the sessions table.", through: &gate)
    gate.hear(speech)

    #expect(gate.decideOnSpokenYes() == .refused(.noPlainYes))
  }

  @Test
  func `does not count a yes that was said about an earlier draft`() {
    var gate = unlockedGate()
    readOut("Use Postgres.", through: &gate)
    gate.hear("Yes.")
    readOut("Use MySQL.", through: &gate)

    #expect(gate.decideOnSpokenYes() == .refused(.noPlainYes))
  }

  @Test(arguments: [
    ("Merge it and push main to republish the website.", InstructionRisk.production),
    ("Commit and push.", .production),
    ("Deploy to production", .production),
    ("Publish the gem", .production),
    ("Tag it and release 1.2.", .production),
    ("Run the migration on production.", .production),
    ("Commit, push and open a pull request.", .production),
    ("Open a pull request and push to main.", .production),
    ("Push the PR branch to main.", .production),
    ("Push the branch from the PR to main.", .production),
    ("Open the file, then push the fix for the PR to main.", .production),
    ("Make the fix and push the PR to main.", .production),
    ("Push the branch for the pull request to main.", .production),
    ("Push the branch and merge the PR into main.", .production),
    ("Push the base branch to master.", .production),
    ("Close the PR, then push it onto master.", .production),
    ("Push the branch, then push it to main as well.", .production),
    ("Push with -f.", .hardToUndo),
    ("Push +main to origin.", .hardToUndo),
    ("Reset the production database.", .hardToUndo),
    ("Dropping the users table is fine.", .hardToUndo),
    ("Delete everything in the uploads folder.", .hardToUndo),
    ("Log the API token so we can see it.", .hardToUndo),
    ("Force-push the branch.", .hardToUndo),
    ("Drop the sessions table.", .hardToUndo),
    ("Delete the release branch and its tag.", .hardToUndo),
    ("Run git reset --hard and start over.", .hardToUndo),
    ("Discard the uncommitted changes.", .hardToUndo),
    ("Rotate the API key", .hardToUndo)
  ])
  func `sends a risky instruction only on an authenticated tap, and says why`(
    _ text: String,
    risk: InstructionRisk
  ) {
    var gate = unlockedGate()
    let draft = gate.propose(text)
    gate.hear("Yes, send it.")

    #expect(draft.risk == risk)
    #expect(gate.decideOnSpokenYes() == .refused(.needsTap))
    #expect(gate.decideOnTap(draft: draft.id, isAuthenticated: false) == .refused(.needsTap))
    #expect(gate.decideOnTap(draft: draft.id, isAuthenticated: true) == .send(draft))
  }

  @Test(arguments: [
    "Commit the change, push the branch and open a pull request against main.",
    "Remove the extra padding and reset the form when it closes.",
    "Delete the old migrations.",
    "Add a password field, and keep the token in the keychain.",
    "Force unwrap it there.",
    "Write the release notes.",
    "Use the key path instead."
  ])
  func `sends an instruction that a commit can take back on a spoken yes`(_ text: String) {
    var gate = unlockedGate()
    let draft = readOut(text, through: &gate)
    gate.hear("Yes, send it.")

    #expect(draft.risk == nil)
    #expect(gate.decideOnSpokenYes() == .send(draft))
  }

  @Test
  func `ignores a spoken yes while the phone is locked unless hands-free sending is on`() {
    var gate = InstructionGate()
    let draft = readOut("Use Postgres.", through: &gate)
    gate.hear("Yes.")
    #expect(gate.decideOnSpokenYes() == .refused(.phoneLocked))

    gate.allowsSpokenYesWhileLocked = true
    #expect(gate.decideOnSpokenYes() == .send(draft))
  }

  @Test
  func `refuses a tap on a draft that has since been reworded`() {
    var gate = unlockedGate()
    let first = gate.propose("Use Postgres.")
    gate.propose("Use MySQL.")

    #expect(gate.decideOnTap(draft: first.id, isAuthenticated: true) == .refused(.draftReplaced))
  }
}
