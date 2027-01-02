public import Foundation
public import PhoneIOCore

/**
 The helper's record of every live agent session, and the way an instruction reaches one.

 Claude Code sessions are reached through their mod, which long-polls `nextCommand(forClaudeSession:loop:)`
 and reports back with `finishCommand(_:outcome:)`. Codex threads are reached through
 `codex queue`. Both agents keep an instruction that arrives mid-turn in their own queue and
 start on it when the turn ends.
 */
public actor SessionRegistry {
  private let codexQueue: any CodexQueueing
  private let timings: Timings
  private let outbox: InstructionOutbox
  private var hasTakenUpOutbox = false

  /// The finished turn each session is at work on an answer to, when the answer came from here.
  private var turnsAnsweredHere: [SessionKey: String] = [:]

  /// How many prompts the person has typed into each session.
  private var promptsFromPerson: [SessionKey: Int] = [:]

  private var sessions: [SessionKey: TrackedSession] = [:]
  private var promptCounts: [SessionKey: Int] = [:]
  private var histories: [SessionKey: SessionHistory] = [:]
  private var promptWaiters: [SessionKey: [UUID: CheckedContinuation<Bool, Never>]] = [:]
  private var commandQueues: [String: [ModCommand]] = [:]
  private var parkedPolls: [String: ParkedPoll] = [:]
  private var pendingOutcomes: [UUID: CheckedContinuation<CommandOutcome?, Never>] = [:]
  private var observers: [UUID: AsyncStream<[SessionSummary]>.Continuation] = [:]

  /// Every live session, in a stable order.
  public var summaries: [SessionSummary] {
    sessions.values.map(\.summary).sorted { $0.key.description < $1.key.description }
  }

  /// Creates a registry that reaches Codex threads through `codexQueue`.
  ///
  /// - Parameters:
  ///   - codexQueue: What queues instructions for Codex threads.
  ///   - timings: How long the registry waits on the agents.
  ///   - outbox: Where instructions on their way to a session are kept.
  ///   - sessions: Sessions the registry knows from the start.
  public init(
    codexQueue: any CodexQueueing = CodexCommandLine(),
    timings: Timings = .init(),
    outbox: InstructionOutbox = .init(),
    sessions: [SessionSummary] = []
  ) {
    self.codexQueue = codexQueue
    self.timings = timings
    self.outbox = outbox
    self.sessions = Dictionary(uniqueKeysWithValues: sessions.map { ($0.key, TrackedSession($0)) })
  }

  /// How long the registry waits on the agents.
  public struct Timings: Sendable {
    /// How long a mod's request for a command is held open before it is told to ask again.
    public var pollHold: Duration = .seconds(240)

    /// How long a Claude Code session has to report that it took an instruction.
    public var claudeAcknowledgement: Duration = .seconds(30)

    /// How long a Codex thread has to start a turn with a queued instruction.
    public var codexAcknowledgement: Duration = .seconds(8)

    public init() {}
  }

  private struct ParkedPoll {
    let ticket: UUID
    let loop: String
    let continuation: CheckedContinuation<CommandPoll, Never>
    let timeout: Task<Void, Never>
  }
}

// MARK: - Session events

extension SessionRegistry {
  /// The sessions as they stand now, and again each time one changes.
  public func updates() -> AsyncStream<[SessionSummary]> {
    let id = UUID()
    let (stream, continuation) = AsyncStream.makeStream(
      of: [SessionSummary].self,
      bufferingPolicy: .bufferingNewest(1)
    )
    continuation.onTermination = { _ in Task { await self.removeObserver(id) } }
    observers[id] = continuation
    continuation.yield(summaries)
    return stream
  }

  func history(of key: SessionKey, within folder: String) -> [SessionHistory.Exchange] {
    guard sessions[key]?.hasStayed(within: folder) == true else { return [] }
    return histories[key]?.exchanges ?? []
  }

  func hasWorkedOnly(within folder: String, session key: SessionKey) -> Bool {
    sessions[key]?.hasWorkedOnly(within: folder) ?? false
  }

  /// Takes in what an agent reported about a session. Reports under an id that could be mistaken
  /// for a command-line option are dropped, since ids are later handed to the agents' own tools.
  func record(_ events: [SessionEvent], for key: SessionKey, workingDirectory: String?) {
    guard key.hasPlainID else { return }
    for event in events {
      record(event, for: key, workingDirectory: workingDirectory)
    }
    publish()
  }

  private func removeObserver(_ id: UUID) {
    observers[id] = nil
  }

  private func publish() {
    for observer in observers.values {
      observer.yield(summaries)
    }
  }

  private func record(_ event: SessionEvent, for key: SessionKey, workingDirectory: String?) {
    guard event != .ended else {
      forget(key)
      return
    }
    var session = sessions[key] ?? .init(key: key)
    if let workingDirectory, !workingDirectory.isEmpty {
      session.move(to: workingDirectory)
    }
    session.apply(event)
    sessions[key] = session
    histories[key, default: .init()].record(event)
    switch event {
      case .prompted(isFromPerson: true, _):
        turnsAnsweredHere[key] = nil
        promptsFromPerson[key, default: 0] += 1
      case .stopped:
        turnsAnsweredHere[key] = nil
      default:
        break
    }
    if case .prompted = event { notePrompt(in: key) }
  }

  private func forget(_ key: SessionKey) {
    sessions[key] = nil
    turnsAnsweredHere[key] = nil
    promptsFromPerson[key] = nil
    promptCounts[key] = nil
    histories[key] = nil
    guard key.product == .claudeCode else { return }
    commandQueues[key.id] = nil
    if let parked = parkedPolls[key.id] {
      release(parked.ticket, session: key.id, with: .command(.wait))
    }
  }

  private func notePrompt(in key: SessionKey) {
    promptCounts[key, default: 0] += 1
    for waiter in (promptWaiters.removeValue(forKey: key) ?? [:]).values {
      waiter.resume(returning: true)
    }
  }
}

// MARK: - The mod's command loop

extension SessionRegistry {
  /// Returns the next command for a Claude Code session, holding the request open until there is
  /// one or the hold runs out.
  func nextCommand(forClaudeSession id: String, loop: String) async -> CommandPoll {
    await takeUpOutbox()
    supersedePoll(ofSession: id, by: loop)
    if let command = dequeueCommand(forSession: id) { return .command(command) }
    return await park(session: id, loop: loop)
  }

  func finishCommand(_ id: UUID, outcome: CommandOutcome) async {
    await outbox.remove(id)
    settle(id, with: outcome)
  }

  /// Keeps the outbox free of instructions too old to deliver, until the task is cancelled.
  func keepOutboxPurged() async {
    await outbox.keepPurged()
  }

  /// Queues what a helper that quit left undelivered, once, for the sessions it was meant for.
  private func takeUpOutbox() async {
    guard !hasTakenUpOutbox else { return }
    hasTakenUpOutbox = true
    for entry in await outbox.takeUndelivered()
    where sessions[entry.session]?.refusesPrompts != true {
      commandQueues[entry.session.id, default: []].append(.submit(entry.text, id: entry.id))
    }
  }

  // periphery:ignore - the tests wait on it, and the scan does not read them
  /// The command loop whose request the registry is holding open for a session, if any.
  func heldLoop(forClaudeSession id: String) -> String? {
    parkedPolls[id]?.loop
  }

  private func dequeueCommand(forSession id: String) -> ModCommand? {
    guard let queue = commandQueues[id], let first = queue.first else { return nil }
    commandQueues[id] = Array(queue.dropFirst())
    return first
  }

  private func supersedePoll(ofSession id: String, by loop: String) {
    guard let parked = parkedPolls[id] else { return }
    release(parked.ticket, session: id, with: parked.loop == loop ? .command(.wait) : .superseded)
  }

  private func park(session id: String, loop: String) async -> CommandPoll {
    let ticket = UUID()
    return await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        let timeout = Task {
          try? await Task.sleep(for: timings.pollHold)
          release(ticket, session: id, with: .command(.wait))
        }
        parkedPolls[id] = .init(
          ticket: ticket,
          loop: loop,
          continuation: continuation,
          timeout: timeout
        )
      }
    } onCancel: {
      Task { await self.release(ticket, session: id, with: .command(.wait)) }
    }
  }

  private func release(_ ticket: UUID, session id: String, with poll: CommandPoll) {
    guard let parked = parkedPolls[id], parked.ticket == ticket else { return }
    parkedPolls[id] = nil
    parked.timeout.cancel()
    parked.continuation.resume(returning: poll)
  }

  private func hand(_ command: ModCommand, toSession id: String) {
    if let parked = parkedPolls[id] {
      release(parked.ticket, session: id, with: .command(command))
    } else {
      commandQueues[id, default: []].append(command)
    }
  }

  /// Waits for the mod's report on a command; `nil` when none came in time.
  private func outcome(of commandID: UUID, inSession id: String) async -> CommandOutcome? {
    await withCheckedContinuation { continuation in
      pendingOutcomes[commandID] = continuation
      Task {
        try? await Task.sleep(for: timings.claudeAcknowledgement)
        commandQueues[id]?.removeAll { $0.id == commandID }
        settle(commandID, with: nil)
      }
    }
  }

  private func settle(_ commandID: UUID, with outcome: CommandOutcome?) {
    pendingOutcomes.removeValue(forKey: commandID)?.resume(returning: outcome)
  }
}

// MARK: - Replies

extension SessionRegistry {
  /// Starts a new turn in a session with the person's instruction.
  public func reply(to request: ReplyRequest) async -> ReplyResult {
    let session: TrackedSession
    do {
      session = try target(of: request)
    } catch {
      return .init(session: request.session, delivery: .refused(error, detail: nil))
    }
    await takeUpOutbox()
    let typedBefore = promptsFromPerson[session.key]
    let delivery = await deliver(request, to: session)
    if delivery == .started, let turnID = request.turnID,
      promptsFromPerson[session.key] == typedBefore
    {
      turnsAnsweredHere[session.key] = turnID
    }
    return .init(session: session.key, delivery: delivery)
  }

  private func target(of request: ReplyRequest) throws(ReplyRefusal) -> TrackedSession {
    let session =
      if let key = request.session { try knownSession(key) } else { try onlyWaitingSession() }
    try checkAcceptsReply(session, toTurn: request.turnID)
    return session
  }

  private func knownSession(_ key: SessionKey) throws(ReplyRefusal) -> TrackedSession {
    guard let session = sessions[key] else { throw .unknownSession }
    return session
  }

  private func onlyWaitingSession() throws(ReplyRefusal) -> TrackedSession {
    let waiting = sessions.values.filter { $0.status == .waiting }
    guard let session = waiting.first else { throw .noWaitingSession }
    guard waiting.count == 1 else { throw .severalWaitingSessions }
    return session
  }

  private func checkAcceptsReply(
    _ session: TrackedSession,
    toTurn turnID: String?
  ) throws(ReplyRefusal) {
    if session.refusesPrompts { throw .sessionWasInterrupted }
    switch session.status {
      case .working:
        // A session at work takes an instruction into its queue, but not an answer to a turn the
        // person has since answered at the keyboard.
        if let turnID, turnID != turnsAnsweredHere[session.key] { throw .turnAlreadyAnswered }
      case .interrupted:
        throw .sessionWasInterrupted
      case .waiting, .idle:
        if let turnID, turnID != session.awaitedTurn?.id { throw .turnAlreadyAnswered }
    }
  }

  private func deliver(_ request: ReplyRequest, to session: TrackedSession) async -> Delivery {
    if let ask = session.ask { return await answer(ask, with: request, inSession: session.key) }
    return switch session.key.product {
      case .claudeCode: await deliverThroughMod(request.text, toSession: session.key)
      case .codex: await deliverThroughQueue(request.text, toThread: session.key)
    }
  }

  private func deliverThroughMod(_ text: String, toSession key: SessionKey) async -> Delivery {
    let command = ModCommand.submit(text)
    if let id = command.id {
      let question = sessions[key]?.awaitedTurn?.question(answeredBy: text)
      await outbox.add(
        .init(id: id, session: key, text: text, answering: question, queuedAt: .now)
      )
    }
    let refusal = await refusal(of: command, bySession: key)
    if let id = command.id { await outbox.remove(id) }
    if let refusal { return refusal }
    let prompt = SessionEvent.prompted(isFromPerson: false, text: text)
    histories[key, default: .init()].record(prompt)
    guard sessions[key]?.status == .working else {
      sessions[key]?.apply(prompt)
      publish()
      return .started
    }
    sessions[key]?.expectQueuedPrompt()
    return .queued
  }

  /// Answers the question a session is paused on, which lets its turn go on.
  private func answer(
    _ ask: PendingAsk,
    with request: ReplyRequest,
    inSession key: SessionKey
  ) async -> Delivery {
    guard let answers = ask.answersByQuestion(request.answers ?? [request.text]) else {
      return .refused(.needsAnswerPerQuestion, detail: nil)
    }
    if let refusal = await refusal(of: .answer(ask.id, with: answers), bySession: key) {
      return refusal
    }
    sessions[key]?.apply(.askSettled)
    publish()
    return .started
  }

  /// Hands the mod a command and waits for its report.
  ///
  /// - Returns: `nil` when the session carried the command out.
  private func refusal(of command: ModCommand, bySession key: SessionKey) async -> Delivery? {
    guard let commandID = command.id else {
      preconditionFailure("A command to carry out has an id")
    }
    hand(command, toSession: key.id)
    guard let outcome = await outcome(of: commandID, inSession: key.id) else {
      return .refused(.sessionUnreachable, detail: nil)
    }
    return outcome.isDelivered ? nil : .refused(.agentRefused, detail: outcome.reason)
  }

  private func deliverThroughQueue(_ text: String, toThread key: SessionKey) async -> Delivery {
    let promptsBefore = promptCounts[key, default: 0]
    do {
      try await codexQueue.queue(text, thread: key.id)
    } catch {
      return .refused(.agentRefused, detail: error.localizedDescription)
    }
    return await promptArrives(in: key, after: promptsBefore) ? .started : .queued
  }

  /// Waits for the thread to take a prompt beyond the `count` it had taken.
  private func promptArrives(in key: SessionKey, after count: Int) async -> Bool {
    guard promptCounts[key, default: 0] == count else { return true }
    let ticket = UUID()
    return await withCheckedContinuation { continuation in
      promptWaiters[key, default: [:]][ticket] = continuation
      Task {
        try? await Task.sleep(for: timings.codexAcknowledgement)
        promptWaiters[key]?.removeValue(forKey: ticket)?.resume(returning: false)
      }
    }
  }
}
