import Foundation
import PhoneIOCore
import Testing

@testable import PhoneIOHelperKit

struct `Previewing what a session waits for` {
  private static func session(answer: String, ask: PendingAsk? = nil) -> SessionSummary {
    SessionSummary(
      key: .init(product: .claudeCode, id: "abc"),
      workingDirectory: "/Projects/Atlas",
      status: .waiting,
      finishedTurn: .init(id: "turn", answer: answer, endedAt: .now),
      ask: ask
    )
  }

  @Test(arguments: [
    (
      "I added the table.\n\nShould I use **Postgres**\nor `SQLite`?\n\nBoth work.",
      "Should I use Postgres or SQLite?"
    ),
    ("I added the table.\n\nAll tests pass.", "All tests pass.")
  ])
  func `picks the paragraph that asks, or the last one`(answer: String, preview: String) {
    #expect(Self.session(answer: answer).waitingFor == preview)
  }

  @Test
  func `puts a multiple-choice question first`() {
    let question = PendingAsk.Question(
      header: "Database",
      question: "Which database?",
      options: [],
      allowsSeveral: false
    )
    let ask = PendingAsk(id: "ask", questions: [question], askedAt: .now)

    #expect(Self.session(answer: "Anything else?", ask: ask).waitingFor == "Which database?")
  }
}
