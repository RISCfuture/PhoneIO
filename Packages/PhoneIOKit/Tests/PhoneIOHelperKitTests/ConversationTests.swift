import Foundation
import PhoneIOCore
import Testing

@testable import PhoneIOHelperKit

struct `Talking about a waiting session` {
  private static let fakeKey = "sk-" + String(repeating: "a", count: 30)

  private static let waiting = SessionSummary(
    key: SessionKey(product: .claudeCode, id: "abc"),
    workingDirectory: "/tmp/phoneio-tests/Rocket",
    status: .waiting,
    finishedTurn: FinishedTurn(
      id: "turn-7",
      answer: "The key is \(fakeKey). Should the sessions table use Postgres or SQLite?",
      endedAt: .now
    )
  )

  private static let report = "All three files are purged at launch, and the old table is deleted."

  /// A session whose last message is `answer`.
  private static func waiting(on answer: String) -> SessionSummary {
    SessionSummary(
      key: waiting.key,
      workingDirectory: waiting.workingDirectory,
      status: .waiting,
      finishedTurn: FinishedTurn(id: "turn-7", answer: answer, endedAt: .now)
    )
  }

  /// A session paused on a question for each label, with one option each.
  private static func asking(_ questions: [(header: String, option: String)]) -> SessionSummary {
    let ask = PendingAsk(
      id: "ask-1",
      questions: questions.map { header, option in
        .init(
          header: header,
          question: "Which one should we use?",
          options: [.init(label: option)],
          allowsSeveral: false
        )
      },
      askedAt: .now
    )
    return SessionSummary(
      key: waiting.key,
      workingDirectory: waiting.workingDirectory,
      status: .waiting,
      finishedTurn: ask.asTurn,
      ask: ask
    )
  }

  private static func emptyHelperFolder() throws -> HelperPaths {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return HelperPaths(directory: directory)
  }

  private static func entry(_ text: String, draftedAt: Date) -> DraftLedger.Entry {
    .init(
      draft: InstructionDraft(text: text),
      session: waiting.key,
      turnID: "turn-7",
      answers: nil,
      draftedAt: draftedAt
    )
  }

  @Test
  func `briefs the voice on a shared project with the agent’s message, less its secrets`()
    async throws
  {
    let fixture = try await CallFixture(waiting: Self.waiting, sharesProject: true)
    _ = try await fixture.connectedCall()

    let briefing = try #require(await fixture.voice.briefings.first)
    #expect(briefing.opening.contains("Postgres or SQLite"))
    #expect(briefing.opening.contains("Rocket"))
    #expect(!briefing.opening.contains(Self.fakeKey))
    #expect(!briefing.backend.instructions.contains(Self.fakeKey))
    #expect(briefing.backend.tools.map(\.name).contains("read_file"))
  }

  @Test
  func `tells the voice nothing about a project that is not shared`() async throws {
    let fixture = try await CallFixture(waiting: Self.waiting, sharesProject: false)
    let (_, voice) = try await fixture.connectedCall()

    let briefing = try #require(await fixture.voice.briefings.first)
    let everything = briefing.instructions + briefing.opening + briefing.backend.instructions
    #expect(!everything.contains("Postgres"))
    #expect(!everything.contains("Rocket"))
    #expect(briefing.backend.tools.map(\.name) == ConversationTool.drafting.map(\.rawValue))
    #expect(await voice.call(.readFile, #"{"path":"README.md"}"#).contains("not shared"))
  }

  @Test
  func `recounts the session’s earlier exchanges without their secrets`() async throws {
    let fixture = try await CallFixture(waiting: Self.waiting, sharesProject: true)
    let (_, voice) = try await fixture.connectedCall()

    let past = await voice.call(.readSession)

    #expect(past.contains("The developer asked: Add a sessions table."))
    #expect(past.contains("Postgres or SQLite"))
    #expect(!past.contains(Self.fakeKey))
  }

  @Test
  func `reads the draft back, sends it on a plain yes and ends the call`() async throws {
    let fixture = try await CallFixture(waiting: Self.waiting, sharesProject: true)
    let (call, voice) = try await fixture.connectedCall()

    _ = await voice.call(.proposeInstruction, #"{"text":"Use Postgres for the sessions table."}"#)
    guard case let .drafted(_, draft) = await fixture.nextMessage() else {
      Issue.record("The phone was not shown the draft.")
      return
    }
    #expect(draft.text == "Use Postgres for the sessions table.")
    let readBack = try #require(await voice.readAloud.first)
    #expect(readBack.contains(draft.text))

    voice.emit(.said(readBack))
    voice.emit(.heard("Yes, send it."))
    #expect(await voice.call(.sendInstruction).hasPrefix("Delivered"))

    let request = try #require(await fixture.sessions.requests.first)
    #expect(request.text == draft.text)
    #expect(request.session == Self.waiting.key)
    #expect(request.turnID == "turn-7")
    #expect(await fixture.nextMessage() == .sent(call, draft: draft.id))
    #expect(await fixture.nextMessage() == .cancelled(call, .instructionSent))
  }

  @Test
  func `sends the chosen option to a session paused on a multiple-choice question`() async throws {
    let question = PendingAsk.Question(
      header: "Database",
      question: "Which database should the sessions table use?",
      options: [.init(label: "Postgres", explanation: "Already deployed."), .init(label: "SQLite")],
      allowsSeveral: false
    )
    let ask = PendingAsk(id: "ask-1", questions: [question], askedAt: .now)
    let asking = SessionSummary(
      key: Self.waiting.key,
      workingDirectory: Self.waiting.workingDirectory,
      status: .waiting,
      finishedTurn: ask.asTurn,
      ask: ask
    )
    let fixture = try await CallFixture(waiting: asking, sharesProject: true)
    let (_, voice) = try await fixture.connectedCall()
    #expect(await fixture.voice.briefings.first?.opening.contains("Already deployed.") == true)

    #expect(
      await voice.call(.proposeInstruction, #"{"text":"Use Postgres."}"#).contains(
        "propose_answers"
      )
    )
    _ = await voice.call(.proposeAnswers, #"{"first":"Postgres","second":null}"#)
    let readBack = try #require(await voice.readAloud.first)
    #expect(readBack == "Here’s your answer. Postgres. Shall I send it?")

    voice.emit(.said(readBack))
    voice.emit(.heard("Yes."))
    #expect(await voice.call(.sendInstruction).hasPrefix("Delivered"))
    let request = try #require(await fixture.sessions.requests.first)
    #expect(request.answers == ["Postgres"])
    #expect(request.turnID == "ask-1")
  }

  @Test(arguments: [
    (true, "Here’s your answer. Database: Postgres. Hosting: Hetzner. Shall I send it?"),
    (false, "Here’s your answer. First: Postgres. Second: Hetzner. Shall I send it?")
  ])
  func `names the agent’s questions aloud only when the project is shared`(
    sharesProject: Bool,
    readBack: String
  ) async throws {
    let fixture = try await CallFixture(
      waiting: Self.asking([("Database", "Postgres"), ("Hosting", "Hetzner")]),
      sharesProject: sharesProject
    )
    let (_, voice) = try await fixture.connectedCall()

    _ = await voice.call(.proposeAnswers, #"{"first":"Postgres","second":"Hetzner"}"#)

    #expect(await voice.readAloud == [readBack])
  }

  @Test(arguments: [
    ("Force-push main to overwrite the remote?", "Yes, go ahead.", "hard to undo"),
    (
      "\(report)\n\nShall I force-push main now?", "Yes, and then tell me when it is done.",
      "hard to undo"
    ),
    ("I can deploy it to production now.\n\nI’m ready when you are.", "Do it.", "production"),
    ("I’d force-push main to fix the history.\n\nShall I go ahead?", "Yes.", "hard to undo"),
    (
      "1. Deploy it now.\n2. Wait for the review.\n\nWhich should I do?", "Proceed with option 1.",
      "production"
    )
  ])
  func `takes a tap to agree to something risky the agent asked about`(
    asked: String,
    reply: String,
    risk: String
  ) async throws {
    let fixture = try await CallFixture(waiting: Self.waiting(on: asked), sharesProject: false)
    let (_, voice) = try await fixture.connectedCall()

    #expect(await sendOnYes(reply, over: voice).hasPrefix("Not sent"))
    #expect(await voice.readAloud.last?.contains(risk) == true)
    #expect(await fixture.sessions.requests.isEmpty)
  }

  @Test(arguments: [
    (
      "\(report)\n\nIs the Mac reachable from your phone?",
      "Yes, the Mac is reachable from my phone, and I am talking to you through it right now."
    ),
    (
      "\(report)\n\nI still need to hear whether the Mac is reachable.",
      "Yes, the Mac is reachable from my phone, and I am talking to you through it right now."
    ),
    (
      "\(report)\n\nWant me to fix the rest the same way?",
      "Fix the remaining findings, add tests for each, and report what you could not resolve."
    )
  ])
  func `sends a harmless reply on a spoken yes whatever the agent’s report went over`(
    asked: String,
    reply: String
  ) async throws {
    let fixture = try await CallFixture(waiting: Self.waiting(on: asked), sharesProject: false)
    let (_, voice) = try await fixture.connectedCall()

    #expect(await sendOnYes(reply, over: voice).hasPrefix("Delivered"))
  }

  @Test
  func `turns to the next waiting session once the first is dealt with, then ends the call`()
    async throws
  {
    let other = SessionSummary(
      key: SessionKey(product: .codex, id: "def"),
      workingDirectory: Self.waiting.workingDirectory,
      status: .waiting,
      finishedTurn: FinishedTurn(id: "turn-2", answer: "Shall I rename the module?", endedAt: .now)
    )
    let fixture = try await CallFixture(waiting: Self.waiting, sharesProject: true)
    await fixture.sessions.set([Self.waiting, other])
    let (call, voice) = try await fixture.connectedCall()
    #expect(await fixture.voice.briefings.first?.opening.contains("1 more waiting session") == true)

    let first = await sendOnYes("Use Postgres.", over: voice)
    #expect(first.contains("rename the module"))
    #expect(await voice.call(.readSession).contains("Add a sessions table"))

    let second = await sendOnYes("Yes, rename it.", over: voice)
    #expect(second.contains("say goodbye"))
    #expect(await fixture.sessions.requests.map(\.session) == [Self.waiting.key, other.key])
    let messages = await fixture.messages(through: .cancelled(call, .instructionSent))
    let drafts = messages.compactMap(\.draft)
    try #require(drafts.count == 2)
    #expect(
      messages == [
        .drafted(call, drafts[0]), .sent(call, draft: drafts[0].id),
        .discussing(call, other.key),
        .drafted(call, drafts[1]), .sent(call, draft: drafts[1].id),
        .cancelled(call, .instructionSent)
      ]
    )
  }

  @Test
  func `takes an unsent draft off the phone when the person leaves the last session be`()
    async throws
  {
    let fixture = try await CallFixture(waiting: Self.waiting, sharesProject: true)
    let (call, voice) = try await fixture.connectedCall()

    _ = await voice.call(.proposeInstruction, #"{"text":"Use Postgres."}"#)
    #expect(await voice.call(.nextSession).contains("say goodbye"))

    let messages = await fixture.messages(through: .cancelled(call, .noLongerNeeded))
    let draft = try #require(messages.first?.draft)
    #expect(
      messages == [
        .drafted(call, draft), .withdrawn(call, draft: draft.id), .cancelled(call, .noLongerNeeded)
      ]
    )
  }

  @Test
  func `confirms the draft it sent and withdraws one made in the meantime`() async throws {
    let fixture = try await CallFixture(waiting: Self.waiting, sharesProject: true)
    let (call, voice) = try await fixture.connectedCall()
    await fixture.sessions.whileReplying {
      _ = await voice.call(.proposeInstruction, #"{"text":"Use SQLite."}"#)
    }

    _ = await sendOnYes("Use Postgres.", over: voice)

    let messages = await fixture.messages(through: .cancelled(call, .instructionSent))
    let drafts = messages.compactMap(\.draft)
    #expect(drafts.map(\.text) == ["Use Postgres.", "Use SQLite."])
    try #require(drafts.count == 2)
    #expect(messages.contains(.sent(call, draft: drafts[0].id)))
    #expect(messages.contains(.withdrawn(call, draft: drafts[1].id)))
  }

  @Test
  func `delivers a draft once when it is tapped while a spoken yes is sending it`() async throws {
    let fixture = try await CallFixture(waiting: Self.waiting, sharesProject: true)
    let (call, voice) = try await fixture.connectedCall()
    _ = await voice.call(.proposeInstruction, #"{"text":"Use Postgres."}"#)
    let draft = try #require(await fixture.nextMessage()?.draft)
    await fixture.sessions.whileReplying {
      await fixture.sessions.whileReplying {}
      await fixture.phoneSends(.sendTapped(call, draft: draft.id, isAuthenticated: false))
    }

    voice.emit(.said("Here’s the instruction. Use Postgres. Shall I send it?"))
    voice.emit(.heard("Yes."))
    #expect(await voice.call(.sendInstruction).hasPrefix("Delivered"))

    #expect(await fixture.sessions.requests.count == 1)
    #expect(
      await fixture.messages(through: .cancelled(call, .instructionSent)) == [
        .sent(call, draft: draft.id), .cancelled(call, .instructionSent)
      ]
    )
  }

  @Test
  func `delivers a draft once when its call ends while it is being sent`() async throws {
    let fixture = try await CallFixture(waiting: Self.waiting, sharesProject: true)
    let (call, voice) = try await fixture.connectedCall()
    _ = await voice.call(.proposeInstruction, #"{"text":"Use Postgres."}"#)
    let draft = try #require(await fixture.nextMessage()?.draft)
    let tap = PhoneMessage.sendTapped(call, draft: draft.id, isAuthenticated: false)
    await fixture.sessions.whileReplying {
      await fixture.sessions.whileReplying {}
      await fixture.phoneSends(.ended(call, .failed), tap)
    }

    await fixture.phoneSends(tap)

    #expect(await fixture.sessions.requests.count == 1)
    #expect(await fixture.nextMessage() == .sent(call, draft: draft.id))
  }

  @Test
  func `confirms a delivered draft again when its tap is repeated`() async throws {
    let other = SessionSummary(
      key: SessionKey(product: .codex, id: "def"),
      workingDirectory: Self.waiting.workingDirectory,
      status: .waiting,
      finishedTurn: FinishedTurn(id: "turn-2", answer: "Shall I rename the module?", endedAt: .now)
    )
    let fixture = try await CallFixture(waiting: Self.waiting, sharesProject: true)
    await fixture.sessions.set([Self.waiting, other])
    let (call, voice) = try await fixture.connectedCall()
    _ = await voice.call(.proposeInstruction, #"{"text":"Use Postgres."}"#)
    let draft = try #require(await fixture.nextMessage()?.draft)
    let tap = PhoneMessage.sendTapped(call, draft: draft.id, isAuthenticated: false)
    await fixture.phoneSends(tap)
    _ = await fixture.messages(through: .discussing(call, other.key))

    await fixture.phoneSends(tap)

    #expect(await fixture.nextMessage() == .sent(call, draft: draft.id))
    #expect(await fixture.sessions.requests.count == 1)
  }

  @Test
  func `tells the phone when a tapped instruction does not reach the session`() async throws {
    let fixture = try await CallFixture(waiting: Self.waiting, sharesProject: true)
    await fixture.sessions.refuseReplies()
    let (call, voice) = try await fixture.connectedCall()
    _ = await voice.call(.proposeInstruction, #"{"text":"Use Postgres."}"#)
    let draft = try #require(await fixture.nextMessage()?.draft)

    let tap = PhoneMessage.sendTapped(call, draft: draft.id, isAuthenticated: false)
    await fixture.phoneSends(tap)
    #expect(await fixture.nextMessage() == .notSent(call, draft: draft.id))
    await fixture.phoneSends(tap)
    #expect(await fixture.nextMessage() == .notSent(call, draft: draft.id))
    #expect(await fixture.sessions.requests.count == 2)

    let replaced = UUID()
    await fixture.phoneSends(.sendTapped(call, draft: replaced, isAuthenticated: false))
    #expect(await fixture.nextMessage() == .notSent(call, draft: replaced))
  }

  @Test(arguments: [true, false])
  func `quotes why a hook dropped an instruction only for a shared project, less its secrets`(
    sharesProject: Bool
  ) async throws {
    let fixture = try await CallFixture(waiting: Self.waiting, sharesProject: sharesProject)
    await fixture.sessions.dropReplies(because: "Blocked: .env holds \(Self.fakeKey)")
    let (_, voice) = try await fixture.connectedCall()

    let result = await sendOnYes("Use Postgres.", over: voice)

    #expect(result.hasPrefix("Not delivered"))
    #expect(result.contains("Blocked: .env") == sharesProject)
    #expect(result.contains("hooks turned the instruction down") != sharesProject)
    #expect(!result.contains(Self.fakeKey))
  }

  @Test
  func `sends a draft left over from a call that was cut off, on a later tap, and only once`()
    async throws
  {
    let fixture = try await CallFixture(waiting: Self.waiting, sharesProject: true)
    let (call, voice) = try await fixture.connectedCall()
    _ = await voice.call(.proposeInstruction, #"{"text":"Use Postgres."}"#)
    let draft = try #require(await fixture.nextMessage()?.draft)
    await fixture.phoneSends(.ended(call, .failed))

    let tap = PhoneMessage.sendTapped(call, draft: draft.id, isAuthenticated: false)
    await fixture.phoneSends(tap)
    await fixture.phoneSends(tap)

    #expect(await fixture.nextMessage() == .sent(call, draft: draft.id))
    #expect(await fixture.nextMessage() == .sent(call, draft: draft.id))
    #expect(await fixture.sessions.requests.map(\.text) == ["Use Postgres."])
  }

  @Test
  func `drops a delivered draft’s text from disk, and still refuses to deliver it twice`()
    async throws
  {
    let paths = try Self.emptyHelperFolder()
    let entry = Self.entry("Use Postgres.", draftedAt: .now)
    let ledger = DraftLedger(paths: paths)
    await ledger.record(entry)
    #expect(try String(contentsOf: paths.drafts, encoding: .utf8).contains("Use Postgres."))

    #expect(await ledger.beginDelivery(of: entry.draft.id))
    await ledger.endDelivery(of: entry.draft.id, isDelivered: true)

    #expect(try !String(contentsOf: paths.drafts, encoding: .utf8).contains("Use Postgres."))
    let restarted = DraftLedger(paths: paths)
    #expect(await restarted.standing(of: entry.draft.id) == .delivered)
    #expect(await !restarted.beginDelivery(of: entry.draft.id))
  }

  @Test
  func `purges an expired draft from disk without waiting for another one`() async throws {
    let paths = try Self.emptyHelperFolder()
    let drafted = Date.now
    await DraftLedger(paths: paths).record(Self.entry("Use Postgres.", draftedAt: drafted))

    await DraftLedger(paths: paths).purgeExpired(at: drafted + DraftLedger.shelfLife)

    #expect(!FileManager.default.fileExists(atPath: paths.drafts.path))
  }

  @Test
  func `keeps a left-over draft that affects production for a tap confirmed with Face ID`()
    async throws
  {
    let fixture = try await CallFixture(waiting: Self.waiting, sharesProject: true)
    let (call, voice) = try await fixture.connectedCall()
    _ = await voice.call(.proposeInstruction, #"{"text":"Push main to republish the website."}"#)
    let draft = try #require(await fixture.nextMessage()?.draft)
    await fixture.phoneSends(.ended(call, .failed))

    await fixture.phoneSends(.sendTapped(call, draft: draft.id, isAuthenticated: false))

    #expect(await fixture.nextMessage() == .notSent(call, draft: draft.id))
    #expect(await fixture.sessions.requests.isEmpty)
  }

  @Test
  func `sends what the person agreed to on a locked phone once they unlock it`() async throws {
    let fixture = try await CallFixture(waiting: Self.waiting, sharesProject: true)
    let (_, voice) = try await fixture.connectedCall()
    await fixture.phoneSends(.unlocked(false))

    #expect(await sendOnYes("Use Postgres.", over: voice).hasPrefix("Not sent yet"))
    #expect(await fixture.sessions.requests.isEmpty)

    await fixture.phoneSends(.unlocked(true))

    #expect(await fixture.sessions.requests.map(\.text) == ["Use Postgres."])
    #expect(await voice.instructions.last?.contains("Delivered") == true)
  }

  @Test
  func `asks again after anything but a plain yes, and sends on the answer to that`() async throws {
    let fixture = try await CallFixture(waiting: Self.waiting, sharesProject: true)
    let (_, voice) = try await fixture.connectedCall()
    _ = await voice.call(.proposeInstruction, #"{"text":"Use Postgres."}"#)
    voice.emit(.said("Here’s the instruction. Use Postgres. Shall I send it?"))
    voice.emit(.heard("Wait, what would SQLite cost us?"))
    #expect(await voice.call(.sendInstruction).hasPrefix("Not sent"))

    voice.emit(.heard("Yes."))

    #expect(await voice.call(.sendInstruction).hasPrefix("Delivered"))
  }

  @Test
  func `holds the line for the agent, and turns to it when it comes straight back`() async throws {
    let fixture = try await CallFixture(
      waiting: Self.waiting,
      sharesProject: true,
      followUp: .seconds(30)
    )
    let (call, voice) = try await fixture.connectedCall()
    await fixture.sessions.whileReplying { [sessions = fixture.sessions] in await sessions.set([]) }

    #expect(await sendOnYes("Use Postgres.", over: voice).contains("line stays open"))
    let back = SessionSummary(
      key: Self.waiting.key,
      workingDirectory: Self.waiting.workingDirectory,
      status: .waiting,
      finishedTurn: FinishedTurn(id: "turn-8", answer: "Which port should it use?", endedAt: .now)
    )
    await fixture.sessions.set([back])

    let news = await voice.instructed.first { _ in true }
    #expect(news?.contains("Which port should it use?") == true)
    let messages = await fixture.messages(through: .discussing(call, back.key))
    #expect(
      messages.suffix(3) == [.lull(call, .holding), .lull(call, nil), .discussing(call, back.key)]
    )
  }

  @Test
  func `ends the call when the agent does not come back while the line is held`() async throws {
    let fixture = try await CallFixture(
      waiting: Self.waiting,
      sharesProject: true,
      followUp: .milliseconds(50)
    )
    let (call, voice) = try await fixture.connectedCall()
    await fixture.sessions.whileReplying { [sessions = fixture.sessions] in await sessions.set([]) }

    _ = await sendOnYes("Use Postgres.", over: voice)

    let messages = await fixture.messages(through: .cancelled(call, .instructionSent))
    #expect(messages.contains(.lull(call, .holding)))
    #expect(await voice.instructions.last?.contains("say goodbye") == true)
  }

  /// Drafts an instruction, has it read out and agreed to, and returns what the model is told.
  private func sendOnYes(_ text: String, over voice: ScriptedVoiceSession) async -> String {
    _ = await voice.call(.proposeInstruction, #"{"text":"\#(text)"}"#)
    voice.emit(.said("Here’s the instruction. \(text) Shall I send it?"))
    voice.emit(.heard("Yes, send it."))
    return await voice.call(.sendInstruction)
  }

  @Test
  func `does not send when the model claims a yes the person never gave`() async throws {
    let fixture = try await CallFixture(waiting: Self.waiting, sharesProject: true)
    let (_, voice) = try await fixture.connectedCall()

    _ = await voice.call(.proposeInstruction, #"{"text":"Use Postgres for the sessions table."}"#)
    voice.emit(
      .said("Here’s the instruction. Use Postgres for the sessions table. Shall I send it?")
    )
    voice.emit(.heard("Hmm, what would SQLite cost us?"))

    #expect(await voice.call(.sendInstruction).hasPrefix("Not sent"))
    #expect(await fixture.sessions.requests.isEmpty)
  }

  @Test
  func `says that a push to main affects production, and sends it only on an authenticated tap`()
    async throws
  {
    let fixture = try await CallFixture(waiting: Self.waiting, sharesProject: true)
    let (call, voice) = try await fixture.connectedCall()

    _ = await voice.call(.proposeInstruction, #"{"text":"Push main to republish the website."}"#)
    let readBack = try #require(await voice.readAloud.last)
    #expect(readBack.contains("affects production"))
    #expect(!readBack.contains("hard to undo"))
    guard case let .drafted(_, draft) = await fixture.nextMessage() else {
      Issue.record("The phone was not shown the draft.")
      return
    }
    voice.emit(.heard("Yes."))
    #expect(await voice.call(.sendInstruction).hasPrefix("Not sent"))
    #expect(await fixture.sessions.requests.isEmpty)

    await fixture.phoneSends(.sendTapped(call, draft: draft.id, isAuthenticated: true))

    #expect(
      await fixture.sessions.requests.map(\.text) == ["Push main to republish the website."]
    )
    #expect(await fixture.coordinator.latestRecord?.delivery == .started)
  }
}

extension HelperMessage {
  /// The draft the message shows, if it shows one.
  fileprivate var draft: InstructionDraft? {
    if case let .drafted(_, draft) = self { draft } else { nil }
  }
}

struct `Continuing delegated work` {
  @Test
  func `continues once the response is complete and every tool call has its result`() {
    var ledger = DelegationLedger()
    ledger.began("d1")
    ledger.requested("a", in: "d1")
    ledger.requested("b", in: "d1")

    let afterFirstResult = ledger.resolved("a")
    let afterCompletion = ledger.completed("d1")
    let afterLastResult = ledger.resolved("b")
    let afterRepeat = ledger.resolved("b")

    #expect(
      [afterFirstResult, afterCompletion, afterLastResult, afterRepeat] == [
        false, false, true, false
      ]
    )
  }

  @Test
  func `does not continue a response that called no tools`() {
    var ledger = DelegationLedger()
    ledger.began("d1")
    let afterCompletion = ledger.completed("d1")

    #expect(!afterCompletion)
  }
}
