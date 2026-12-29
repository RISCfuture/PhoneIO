import Foundation
import PhoneIOCore

/// Made-up sessions, speech and instructions for previews and UI tests.
enum SampleData {
  static let unsentInstruction = unsent("Use Postgres, and add an index on the due date.")
  static let unsentRiskyInstruction = unsent(
    "Merge the pull request and push main, which republishes the website."
  )

  static let invitation = PairingInvitation(
    endpoint: URL(string: "wss://studio.example.ts.net/link") ?? URL(filePath: "/"),
    token: "sample",
    macName: "Studio"
  )

  static let sessions = [working, waiting, waitingOnChoice, idle, interrupted]

  static let waiting = SessionSummary(
    key: .init(product: .claudeCode, id: "sample-website"),
    workingDirectory: "/Users/me/Projects/Website",
    status: .waiting,
    finishedTurn: .init(
      id: "turn",
      answer: """
        I’ve added the `sessions` table and its model, and every test passes.

        Before I write the migration: should I use **Postgres**, which production runs, or keep \
        SQLite so local setup stays simple?
        """,
      endedAt: .now - 12 * 60
    )
  )

  static let waitingOnChoice = SessionSummary(
    key: .init(product: .claudeCode, id: "sample-weather"),
    workingDirectory: "/Users/me/Projects/Weather",
    status: .waiting,
    finishedTurn: .init(
      id: "ask",
      answer: "Which units should the forecast use?",
      endedAt: .now - 3 * 60
    ),
    ask: .init(
      id: "ask",
      questions: [
        .init(
          header: "Units",
          question: "Which units should the forecast use?",
          options: [
            .init(label: "Match the region", explanation: "Follows the phone’s settings."),
            .init(label: "Always metric")
          ],
          allowsSeveral: false
        )
      ],
      askedAt: .now - 3 * 60
    )
  )

  static let working = SessionSummary(
    key: .init(product: .codex, id: "sample-server"),
    workingDirectory: "/Users/me/Projects/Server",
    status: .working,
    finishedTurn: nil
  )

  static let idle = SessionSummary(
    key: .init(product: .claudeCode, id: "sample-notes"),
    workingDirectory: "/Users/me/Projects/Release Notes",
    status: .idle,
    finishedTurn: nil
  )

  static let interrupted = SessionSummary(
    key: .init(product: .codex, id: "sample-scripts"),
    workingDirectory: "/Users/me/Projects/Scripts",
    status: .interrupted,
    finishedTurn: nil
  )

  static let draft = InstructionDraft(
    text: "Use Postgres for the sessions table, and add a migration."
  )

  static let secondDraft = InstructionDraft(text: "Use SQLite instead.")

  static let riskyDraft = InstructionDraft(
    text: "Merge the pull request and push main, which republishes the website."
  )

  static let longDraft = InstructionDraft(
    text: """
      Use Postgres for the sessions table, and add a migration that creates it with an index on \
      the person and another on the time the session was last used. Keep SQLite working for local \
      setup, so choose the database from the environment and write the queries so that both accept \
      them.

      Then add tests for signing in, for a session that has expired, and for two devices signed in \
      at once. Run them against both databases and tell me about any that differ.

      Update the setup guide to explain how to start Postgres locally, and mention that nobody has \
      to unless they are changing the schema. When all of that passes, stop and show me the \
      migration before you go on to the settings page.
      """
  )

  /// What is said in a call, in turn.
  static let conversation: [(speaker: Caption.Speaker, text: String)] = [
    (
      .agent,
      """
      Hi, it’s PhoneIO. The website session has added the sessions table, and it wants to know \
      which database the migration is for: Postgres or SQLite.
      """
    ),
    (.person, "What does the project use today?"),
    (.agent, "Production runs Postgres. SQLite is only used by the tests."),
    (.person, "Then go with Postgres.")
  ]

  /// What is said in a call that is still going, with the agent the last to speak.
  static let unfinishedConversation =
    conversation + [
      (.agent, "All right. Postgres for the sessions table, with a migration. Anything else?")
    ]

  /// What is said in a call that ends in an instruction that affects production.
  static let riskyConversation: [(speaker: Caption.Speaker, text: String)] = [
    (
      .agent,
      """
      Hi, it’s PhoneIO. The website’s tests all pass. What should it do next?
      """
    ),
    (.person, "Merge it and push main.")
  ]

  private static func unsent(_ text: String) -> UnsentInstruction {
    var unsent = UnsentInstructions()
    unsent.take(.init(text: text), in: CallID(), for: nil)
    return unsent.all[0]
  }
}
