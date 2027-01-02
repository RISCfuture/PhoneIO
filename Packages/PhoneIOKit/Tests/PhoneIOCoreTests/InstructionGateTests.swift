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

  @Test(arguments: [
    "Yes.", "Yep, send it", "That’s right, go ahead", "OK, do it", "yep go ahead",
    "Sounds good, send it.", "Um, yes please.", "Yes. Yes, send it."
  ])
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
    "", "No, wait.", "Yes, but use MySQL instead", "Not right", "Hmm, what about SQLite?",
    "Can you read that again, please?", "What does it do?", "That won’t work, do something else.",
    "I can't do that right now", "It doesn’t look right", "Yes?", "Do not send it", "Good"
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
    ("Rotate the API key", .hardToUndo),
    ("Merge this into main.", .production),
    ("Merge the new login feature into master.", .production),
    ("Merge the pull request.", .production),
    ("Ship it to production", .production),
    ("Submit the build to the App Store.", .production),
    ("Run terraform destroy", .hardToUndo),
    ("git clean -fdx", .hardToUndo),
    ("git restore .", .hardToUndo),
    ("rm --recursive --force build", .hardToUndo),
    ("kubectl delete namespace payments", .hardToUndo),
    ("Delete the untracked files.", .hardToUndo),
    ("terraform apply", .unclear),
    ("Run ./scripts/reindex.sh", .unclear),
    ("Run the cleanup script.", .unclear),
    ("python scripts/seed.py", .unclear),
    ("Call the tool with --all", .unclear),
    ("Supprime la base de données", .unclear),
    ("Borra todo", .unclear),
    ("Add the 删除数据库 step", .unclear),
    ("Supprime the whole database", .unclear),
    ("Take the site offline", .production),
    ("Shut down the server.", .production),
    ("Turn off authentication for the API", .production),
    ("Turn the firewall off.", .production),
    ("Disable the rate limiter.", .production),
    ("Skip the CI checks.", .production),
    ("Remove the whole Sources tree", .hardToUndo),
    ("Charge the customers.", .hardToUndo),
    ("Refund all pending orders.", .hardToUndo),
    ("Send an email to all users.", .hardToUndo),
    ("Close all the open issues", .hardToUndo),
    ("Reset to the last commit", .hardToUndo),
    ("Drop the last two commits.", .hardToUndo),
    ("make clean", .hardToUndo)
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
    "Use the key path instead.",
    "Use Postgres.",
    "Add a test for the parser",
    "Rename that variable",
    "Rename ParserDelegate to ParserCoordinator.",
    "Run the tests again, then fix the merge conflict with main.",
    "Merge main into the branch.",
    "Make it run faster on older phones.",
    "Document the --verbose flag in the help.",
    "Remove the unused import",
    "Turn off the verbose logging",
    "Commit that and open a pull request",
    "Reset the form state when the view disappears",
    "Add a refund button for users.",
    "Pull down the latest changes.",
    "Add appropriate tests, run relevant tests and lint, and report what you could not resolve."
  ])
  func `sends an instruction that a commit can take back on a spoken yes`(_ text: String) {
    var gate = unlockedGate()
    let draft = readOut(text, through: &gate)
    gate.hear("Yes, send it.")

    #expect(draft.risk == nil)
    #expect(gate.decideOnSpokenYes() == .send(draft))
  }

  @Test(arguments: [
    ("Yes", "Force-push main to overwrite the remote?", InstructionRisk.hardToUndo),
    ("Proceed with option 1", "1. Deploy it now.\n2. Wait for the review.", .production),
    ("Drop it.", "Nothing uses the old sessions table.", .hardToUndo),
    ("yes", "Want me to charge the customers now?", .hardToUndo),
    ("Yes, go ahead.", "Veux-tu que je supprime la base de données ?", .unclear),
    ("Go ahead.", "Should I run ./scripts/reindex.sh next?", .unclear)
  ])
  func `takes a tap for an instruction that agrees to something risky`(
    _ text: String,
    question: String,
    risk: InstructionRisk
  ) {
    var gate = unlockedGate()

    #expect(gate.propose(text, answering: question).risk == risk)
    #expect(gate.decideOnSpokenYes() == .refused(.needsTap))
  }

  @Test(arguments: [
    ("Postgres", "Should the sessions table use Postgres or SQLite? Postgres is already deployed."),
    ("Add the docs too.", "I’ve pushed it, and we deleted the old table. What should I do next?")
  ])
  func `judges a question by what it proposes, not by what the agent has done`(
    _ text: String,
    question: String
  ) {
    #expect(InstructionRisk(of: text, answering: question) == nil)
  }

  @Test(arguments: [
    ("Yes", Deference.whole),
    ("Do it.", .whole),
    ("Go ahead and push it to the branch we talked about", .whole),
    ("Proceed with option 1", .whole),
    ("Use the second one, but keep the old name for it", .whole),
    ("No, leave it as it is for now please", .whole),
    (
      "Yes, the Mac is reachable from my phone, and I’m talking to you through it right now.",
      .opening
    ),
    ("Fix the remaining findings, add tests for each, and report what you could not resolve.", nil)
  ])
  func `tells a reply that rests on the question from one in its own words`(
    _ reply: String,
    deference: Deference?
  ) {
    #expect(Deference(of: reply) == deference)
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
