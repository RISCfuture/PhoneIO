import Foundation
import PhoneIOCore
import Testing

@testable import PhoneIOHelperKit

struct `Remembering a session’s exchanges` {
  private static func turn(_ answer: String) -> SessionEvent {
    .turnFinished(FinishedTurn(id: answer, answer: answer, endedAt: .now))
  }

  @Test
  func `pairs each prompt with its answer and keeps an answer whose prompt went unseen`() {
    var history = SessionHistory()
    for event in [
      Self.turn("a0"), .prompted(isFromPerson: true, text: "p1"), .becameBusy, Self.turn("a1"),
      .prompted(isFromPerson: false, text: "p2")
    ] {
      history.record(event)
    }

    #expect(
      history.exchanges == [
        .init(prompt: nil, answer: "a0"), .init(prompt: "p1", answer: "a1"),
        .init(prompt: "p2", answer: nil)
      ]
    )
  }

  @Test
  func `keeps only the latest twelve exchanges`() {
    var history = SessionHistory()
    for index in 1...15 {
      history.record(.prompted(isFromPerson: true, text: "p\(index)"))
    }

    #expect(history.exchanges.map(\.prompt) == (4...15).map { "p\($0)" })
  }

  @Test
  func `reports a session under the folder that holds all its work, and withholds one with none`()
    async
  {
    let fixture = RegistryFixture()
    let key = RegistryFixture.claude
    await fixture.registry.record(
      [.prompted(isFromPerson: true, text: "private"), Self.turn("private answer")],
      for: key,
      workingDirectory: "/private"
    )
    #expect(await fixture.registry.summaries.first?.finishedTurn != nil)

    await fixture.registry.record([.becameQuiet], for: key, workingDirectory: "/private/shared")
    #expect(await fixture.registry.summaries.first?.workingDirectory == "/private")
    #expect(await fixture.registry.summaries.first?.finishedTurn != nil)

    await fixture.registry.record(
      [.prompted(isFromPerson: true, text: "shared"), Self.turn("shared answer"), .becameQuiet],
      for: key,
      workingDirectory: "/private/shared"
    )
    let registry = fixture.registry
    #expect(await fixture.status(of: key) == .waiting)
    #expect(await registry.history(of: key, within: "/private/shared").isEmpty)
    #expect(await registry.history(of: key, within: "/private").count == 2)

    await registry.record([.becameQuiet], for: key, workingDirectory: "/elsewhere")
    #expect(await fixture.status(of: key) == .idle)
    #expect(await registry.summaries.first { $0.key == key }?.finishedTurn == nil)

    await fixture.finishTurn("turn", in: RegistryFixture.codex)
    #expect(await registry.hasWorkedOnly(within: "/project", session: RegistryFixture.codex))

    let resumed = SessionKey(product: .codex, id: "resumed-thread")
    await registry.record([.started(isFresh: false)], for: resumed, workingDirectory: "/project")
    #expect(await registry.hasWorkedOnly(within: "/project", session: resumed) == false)
  }
}
