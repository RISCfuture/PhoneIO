import Foundation
import PhoneIOCore
import Testing

@testable import PhoneIOHelperKit

struct `Replying to a session` {
  private let fixture = RegistryFixture()

  @Test
  func `starts a turn through the Claude Code mod's command loop`() async throws {
    await fixture.finishTurn("turn-1", in: RegistryFixture.claude)
    let poll = await fixture.poll()

    async let result = fixture.registry.reply(to: .init(turnID: "turn-1", text: "Use Postgres."))
    let command = try #require(await poll.value.submission)
    #expect(command.text == "Use Postgres.")
    await fixture.registry.finishCommand(command.id, outcome: .init(isDelivered: true, reason: nil))

    #expect(await result == .init(session: RegistryFixture.claude, delivery: .started))
    #expect(await fixture.status(of: RegistryFixture.claude) == .idle)
  }

  @Test
  func `answers the question a Claude Code session is paused on, which lets its turn go on`()
    async throws
  {
    let question = PendingAsk.Question(
      header: "Database",
      question: "Which database?",
      options: [.init(label: "Postgres"), .init(label: "SQLite")],
      allowsSeveral: false
    )
    await fixture.registry.record(
      [
        .started(isFresh: true), .becameBusy,
        .asked(.init(id: "ask-1", questions: [question], askedAt: .now))
      ],
      for: RegistryFixture.claude,
      workingDirectory: "/project"
    )
    #expect(await fixture.status(of: RegistryFixture.claude) == .waiting)
    let poll = await fixture.poll()

    async let result = fixture.registry.reply(to: .init(turnID: "ask-1", text: "Postgres"))
    guard case .command(let command) = await poll.value, let id = command.id else {
      Issue.record("The mod was handed no command.")
      return
    }
    #expect(command == .answer("ask-1", with: ["Which database?": "Postgres"], id: id))
    await fixture.registry.finishCommand(id, outcome: .init(isDelivered: true, reason: nil))

    #expect(await result.delivery == .started)
    #expect(await fixture.status(of: RegistryFixture.claude) == .working)
  }

  @Test
  func `passes on the reason Claude Code dropped the prompt`() async throws {
    await fixture.finishTurn("turn-1", in: RegistryFixture.claude)
    let poll = await fixture.poll()

    async let result = fixture.registry.reply(to: .init(text: "Use Postgres."))
    let command = try #require(await poll.value.submission)
    await fixture.registry.finishCommand(
      command.id,
      outcome: .init(isDelivered: false, reason: "a Stop stands")
    )

    #expect(await result.delivery == .refused(.agentRefused, detail: "a Stop stands"))
    #expect(await fixture.status(of: RegistryFixture.claude) == .waiting)
  }

  @Test
  func `queues a second instruction behind the turn the first one started`() async throws {
    await fixture.finishTurn("turn-1", in: RegistryFixture.claude)
    var poll = await fixture.poll()
    async let first = fixture.registry.reply(to: .init(turnID: "turn-1", text: "Use Postgres."))
    var command = try #require(await poll.value.submission)
    await fixture.registry.finishCommand(command.id, outcome: .init(isDelivered: true, reason: nil))
    #expect(await first.delivery == .started)
    await fixture.record(.becameBusy, in: RegistryFixture.claude)

    poll = await fixture.poll()
    async let second = fixture.registry.reply(
      to: .init(session: RegistryFixture.claude, turnID: "turn-1", text: "Add an index.")
    )
    command = try #require(await poll.value.submission)
    #expect(command.text == "Add an index.")
    await fixture.registry.finishCommand(command.id, outcome: .init(isDelivered: true, reason: nil))
    #expect(await second.delivery == .queued)

    await fixture.finishTurn("turn-2", in: RegistryFixture.claude)
    #expect(await fixture.status(of: RegistryFixture.claude) == .idle)
    await fixture.finishTurn("turn-3", in: RegistryFixture.claude)
    #expect(await fixture.status(of: RegistryFixture.claude) == .waiting)
  }

  @Test
  func `refuses to queue an answer to a turn the person has since answered at the keyboard`()
    async
  {
    await fixture.finishTurn("turn-1", in: RegistryFixture.claude)
    await fixture.record(.prompted(isFromPerson: true), in: RegistryFixture.claude)
    await fixture.record(.becameBusy, in: RegistryFixture.claude)

    let result = await fixture.registry.reply(
      to: .init(session: RegistryFixture.claude, turnID: "turn-1", text: "Use Postgres.")
    )
    #expect(result.delivery == .refused(.turnAlreadyAnswered, detail: nil))
  }

  @Test
  func `hands over an instruction a helper that quit left undelivered`() async throws {
    let outbox = InstructionOutbox()
    let left = InstructionOutbox.Entry(
      id: UUID(),
      session: RegistryFixture.claude,
      text: "Use Postgres.",
      queuedAt: .now
    )
    let stale = InstructionOutbox.Entry(
      id: UUID(),
      session: RegistryFixture.claude,
      text: "Use MySQL.",
      queuedAt: .now - InstructionOutbox.shelfLife
    )
    await outbox.add(stale)
    await outbox.add(left)
    await outbox.add(
      .init(id: UUID(), session: RegistryFixture.claude, text: "Push main.", queuedAt: .now)
    )
    let restarted = RegistryFixture(outbox: outbox)

    let command = await restarted.registry.nextCommand(
      forClaudeSession: RegistryFixture.claude.id,
      loop: "loop-1"
    )
    #expect(command == .command(.submit("Use Postgres.", id: left.id)))
    #expect(await outbox.undelivered().isEmpty)
  }

  @Test
  func `purges from disk an instruction that comes due while the helper runs`() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let paths = HelperPaths(directory: directory)
    let outbox = InstructionOutbox(paths: paths)
    await outbox.add(
      .init(
        id: UUID(),
        session: RegistryFixture.claude,
        text: "Use Postgres.",
        queuedAt: .now - InstructionOutbox.shelfLife + 0.5
      )
    )
    let permissions = try FileManager.default.attributesOfItem(atPath: paths.outbox.path)
    #expect(permissions[.posixPermissions] as? Int == 0o600)

    let purging = Task { await outbox.keepPurged() }
    defer { purging.cancel() }
    while FileManager.default.fileExists(atPath: paths.outbox.path) {
      try await Task.sleep(for: .milliseconds(50))
    }
  }

  @Test
  func `never hands a later command loop an instruction that timed out`() async {
    await fixture.finishTurn("turn-1", in: RegistryFixture.claude)

    let result = await fixture.registry.reply(to: .init(text: "Use Postgres."))
    #expect(result.delivery == .refused(.sessionUnreachable, detail: nil))

    let poll = await fixture.poll()
    await fixture.record(.ended, in: RegistryFixture.claude)
    #expect(await poll.value == .command(.wait))
  }

  @Test
  func `ends an older command loop when a newer one of the same session asks`() async {
    let older = await fixture.poll(loop: "before-reload")
    let newer = await fixture.poll(loop: "after-reload")

    #expect(await older.value == .superseded)
    await fixture.record(.ended, in: RegistryFixture.claude)
    #expect(await newer.value == .command(.wait))
  }

  @Test
  func `ignores a session whose id could pass for a command-line option`() async {
    let smuggled = SessionKey(product: .codex, id: "--dangerously-bypass-approvals-and-sandbox")

    await fixture.finishTurn("turn-1", in: smuggled)

    #expect(await fixture.status(of: smuggled) == nil)
  }

  @Test
  func `refuses an answer to a turn the person already answered at the keyboard`() async {
    await fixture.finishTurn("turn-1", in: RegistryFixture.claude)
    await fixture.record(.prompted(isFromPerson: true), in: RegistryFixture.claude)
    await fixture.finishTurn("turn-2", in: RegistryFixture.claude)

    let result = await fixture.registry.reply(
      to: .init(session: RegistryFixture.claude, turnID: "turn-1", text: "Use Postgres.")
    )
    #expect(result.delivery == .refused(.turnAlreadyAnswered, detail: nil))
  }

  @Test
  func `refuses a session the person stopped until they type in it again`() async {
    await fixture.finishTurn("turn-1", in: RegistryFixture.claude)
    await fixture.record(.stopped, in: RegistryFixture.claude)
    await fixture.record(.becameBusy, in: RegistryFixture.claude)
    let stopped = await fixture.registry.reply(
      to: .init(session: RegistryFixture.claude, text: "Go on.")
    )
    #expect(stopped.delivery == .refused(.sessionWasInterrupted, detail: nil))

    await fixture.record(.becameQuiet, in: RegistryFixture.claude)
    await fixture.record(.prompted(isFromPerson: true), in: RegistryFixture.claude)
    #expect(await fixture.status(of: RegistryFixture.claude) == .idle)
  }

  @Test
  func `asks which session when the reply names none and several wait`() async {
    await fixture.finishTurn("turn-1", in: RegistryFixture.claude)
    await fixture.finishTurn("turn-a", in: RegistryFixture.codex)

    let result = await fixture.registry.reply(to: .init(text: "Yes."))
    #expect(result.delivery == .refused(.severalWaitingSessions, detail: nil))
  }

  @Test
  func `reports a Codex turn started once the thread takes the queued message`() async {
    await fixture.finishTurn("turn-a", in: RegistryFixture.codex)
    await fixture.queue.whenQueued { [fixture] in
      await fixture.record(.prompted(isFromPerson: true), in: RegistryFixture.codex)
    }

    let result = await fixture.registry.reply(to: .init(text: "Ship it."))
    #expect(result == .init(session: RegistryFixture.codex, delivery: .started))
    #expect(await fixture.queue.messages == ["Ship it."])
  }

  @Test
  func `reports a Codex message as queued when the thread does not start on it`() async {
    await fixture.finishTurn("turn-a", in: RegistryFixture.codex)

    let result = await fixture.registry.reply(to: .init(text: "Ship it."))
    #expect(result.delivery == .queued)
  }
}

extension CommandPoll {
  /// The id and text of the submission this poll carries, if it carries one.
  fileprivate var submission: (id: UUID, text: String)? {
    guard case .command(let command) = self, let id = command.id, let text = command.text else {
      return nil
    }
    return (id, text)
  }
}
