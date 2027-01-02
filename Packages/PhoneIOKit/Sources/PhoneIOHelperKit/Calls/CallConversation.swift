import Foundation
import PhoneIOCore

/// One call's talk about the waiting sessions, one at a time: answers the tool calls of the model
/// behind the voice, and sends each drafted instruction once the gate releases it.
actor CallConversation {
  private let call: CallID
  private let voice: any VoiceSession
  private let projects: @Sendable (SessionSummary) async -> ProjectTools?
  private let sessions: any SessionAnswering
  private let consultant: any SessionConsulting
  private let link: PhoneLink
  private let timings: Timings
  private let whenFinished: @Sendable () async -> Void

  /// The session the call is about now.
  private var subject: SessionSummary

  /// The current session's project, when it is shared with calls.
  private var project: ProjectTools?

  /// The turn of each session the call has dealt with, by sending an instruction or by leaving
  /// the session be.
  private(set) var settled: [SessionKey: String] = [:]

  /// The sessions that took an instruction in this call and have not come back since.
  private var awaited: Set<SessionKey> = []

  /// The drafts a session has taken.
  private var deliveredDrafts: Set<UUID> = []
  private var latestDelivered: UUID?

  private var gate: InstructionGate
  private let drafts: DraftLedger

  /// The draft the person agreed to aloud on a locked phone, which goes once they unlock it.
  private var agreedWhileLocked: UUID?

  /// The wait, with everything dealt with, for an agent to come straight back.
  private var hold: Task<Void, Never>?
  private var holdEnds = ContinuousClock.now

  private var isVoiceWorking = false

  /// Why the call is quiet, as the phone was last told.
  private var lull: CallLull?

  /// The answers the draft stands for, when the session is paused on a multiple-choice question.
  private var draftedAnswers: [String]?

  /// The instruction awaiting the person's go-ahead.
  var draft: InstructionDraft? { gate.draft }

  /// What became of the latest instruction; `nil` until one is sent.
  private(set) var delivery: Delivery?

  /// Whether any session took an instruction during the call.
  private(set) var hasSent = false

  /// Whether the call has dealt with every waiting session.
  private(set) var isFinished = false

  private var isDelivered: Bool {
    switch delivery {
      case .started, .queued: true
      case .refused, nil: false
    }
  }

  init(
    call: CallID,
    subject: SessionSummary,
    voice: any VoiceSession,
    project: ProjectTools?,
    projects: @escaping @Sendable (SessionSummary) async -> ProjectTools? = { _ in nil },
    sessions: any SessionAnswering,
    consultant: any SessionConsulting,
    link: PhoneLink,
    gate: InstructionGate,
    drafts: DraftLedger = .init(),
    timings: Timings = .init(),
    whenFinished: @escaping @Sendable () async -> Void = {}
  ) {
    self.drafts = drafts
    self.call = call
    self.subject = subject
    self.voice = voice
    self.project = project
    self.projects = projects
    self.sessions = sessions
    self.consultant = consultant
    self.link = link
    self.gate = gate
    self.timings = timings
    self.whenFinished = whenFinished
  }

  /// Takes in a fragment of what the person said.
  func heard(_ fragment: String) {
    gate.hear(fragment)
    extendHold()
  }

  /// Takes in a fragment of what the voice said.
  func said(_ fragment: String) {
    gate.hearVoice(fragment)
  }

  /// Takes in whether the phone is unlocked, and sends the draft the person agreed to aloud while
  /// it was locked.
  ///
  /// - Returns: Whether the call has now dealt with every waiting session.
  @discardableResult
  func setPhoneUnlocked(_ isUnlocked: Bool) async -> Bool {
    gate.isPhoneUnlocked = isUnlocked
    guard isUnlocked, let agreed = agreedWhileLocked, gate.draft?.id == agreed,
      case .send(let draft) = gate.decideOnSpokenYes()
    else { return isFinished }
    agreedWhileLocked = nil
    if let report = await deliver(draft) {
      await voice.instruct("The developer unlocked the phone. \(report)")
    }
    return isFinished
  }

  /// Carries out a tool call and returns its result to the model.
  ///
  /// - Returns: Whether the call has now dealt with every waiting session.
  @discardableResult
  func answer(_ request: ToolRequest) async -> Bool {
    extendHold()
    let output = await output(for: request)
    await voice.resolve(request, with: output)
    return isFinished
  }

  /// Takes in whether the model behind the voice is at work on something.
  func setWorking(_ isWorking: Bool) async {
    isVoiceWorking = isWorking
    await reportLull()
  }

  /// Tells a phone that has come back onto the link where the call stands.
  func resync() async {
    await link.send(.discussing(call, subject.key))
    if let draft = gate.draft {
      await link.send(.drafted(call, draft))
    } else if let latestDelivered {
      await link.send(.sent(call, draft: latestDelivered))
    }
    if let lull { await link.send(.lull(call, lull)) }
  }

  /// Stops waiting for anything, as the call ends.
  func stop() {
    hold?.cancel()
    hold = nil
  }

  /// Handles a tap on Send for the draft the phone was showing. A tap on a draft already delivered
  /// is only confirmed again, since the phone may have missed the first confirmation, and one on a
  /// draft still on its way is left to that delivery to confirm.
  ///
  /// - Returns: Whether the call has now dealt with every waiting session.
  @discardableResult
  func tapped(draft id: UUID, isAuthenticated: Bool) async -> Bool {
    if deliveredDrafts.contains(id) {
      await link.send(.sent(call, draft: id))
      return isFinished
    }
    switch gate.decideOnTap(draft: id, isAuthenticated: isAuthenticated) {
      case .send(let draft):
        if let report = await deliver(draft) { await voice.instruct(report) }
      case .refused(let refusal):
        await link.send(.notSent(call, draft: id))
        await voice.instruct(refusal.guidanceAfterTap)
    }
    return isFinished
  }

  struct Timings: Sendable {
    /// How long to wait for the transcript of a yes the model has already heard.
    var transcriptLag: Duration = .seconds(2)

    var transcriptPoll: Duration = .milliseconds(200)

    /// How long the line stays open, with everything dealt with, for an agent to come straight
    /// back; zero ends the call at once.
    var followUp: Duration = .zero

    var followUpPoll: Duration = .seconds(1)
  }
}

// MARK: - Tools

extension CallConversation {
  private static let noProjectAccess =
    "This project is not shared with calls, so its files cannot be looked up. Say so briefly."
  private static let pastElsewhere = """
    The coding agent cannot be asked: this session has worked outside the shared project, or began \
    before the helper was watching it. Use the other tools, and say so briefly if they cannot \
    answer.
    """

  private func output(for request: ToolRequest) async -> String {
    guard let tool = ConversationTool(rawValue: request.name) else {
      return "There is no such tool."
    }
    let arguments = ConversationTool.Arguments(json: request.arguments)
    switch tool {
      case .searchCode:
        return await project?.searchCode(pattern: arguments.pattern ?? "", glob: arguments.glob)
          ?? Self.noProjectAccess
      case .readFile:
        return project?.readFile(
          path: arguments.path ?? "",
          startLine: arguments.startLine,
          lineCount: arguments.lineCount
        ) ?? Self.noProjectAccess
      case .listFiles:
        return project?.listFiles(path: arguments.path) ?? Self.noProjectAccess
      case .gitStatus:
        return await project?.gitStatus() ?? Self.noProjectAccess
      case .readSession:
        return project == nil ? Self.noProjectAccess : await recentExchanges(arguments.turns)
      case .askSession:
        return await askSession(arguments.question ?? "")
      case .proposeInstruction:
        return await proposeInstruction(arguments.text ?? "")
      case .proposeAnswers:
        return await proposeAnswers(arguments.answers)
      case .sendInstruction:
        return await sendOnSpokenYes()
      case .nextSession:
        return "This session is left as it is. \(await turnToNextSession())"
      case .endCall:
        return await endCall()
    }
  }
}

// MARK: - The session's past

extension CallConversation {
  private static let defaultTurns = 3
  private static let historyLimit = 6_000

  /// Asks the session's agent, whose copy knows all the session has seen, only when all of that
  /// comes from the shared project.
  private func askSession(_ question: String) async -> String {
    guard project != nil else { return Self.noProjectAccess }
    let subject = subject
    let folder = subject.workingDirectory
    guard await sessions.hasWorkedOnly(within: folder, session: subject.key) else {
      return Self.pastElsewhere
    }
    return await consultant.ask(question, of: subject)
  }

  /// The latest exchanges as text, with secrets taken out; the newest survive when it runs long.
  private func recentExchanges(_ turns: Int?) async -> String {
    let exchanges = await sessions.history(of: subject.key, within: subject.workingDirectory)
      .suffix(max(1, turns ?? Self.defaultTurns))
    guard !exchanges.isEmpty else { return "Nothing of this session’s past is on record." }
    let text = exchanges.map(\.narration).joined(separator: "\n\n")
    return String(SecretScan.redact(text).suffix(Self.historyLimit))
  }
}

extension SessionHistory.Exchange {
  fileprivate var narration: String {
    """
    The developer asked: \(prompt ?? "(not on record)")
    The agent answered: \(answer ?? "(it has not answered yet)")
    """
  }
}

// MARK: - Drafting and sending

extension CallConversation {
  private static let alreadyOnItsWay = """
    This instruction is already on its way to the session. Reply with nothing more, and do not \
    send it again.
    """

  private func proposeInstruction(_ text: String) async -> String {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return "Give the instruction’s text." }
    guard subject.ask == nil else {
      return "This session is paused on a multiple-choice question. Call propose_answers instead."
    }
    return await propose(text, answering: nil)
  }

  private func proposeAnswers(_ answers: [String]) async -> String {
    guard let ask = subject.ask else {
      return "This session asks no multiple-choice question. Call propose_instruction instead."
    }
    guard answers.count == ask.questions.count else {
      return "Give one answer for each of the \(ask.questions.count) questions, in order."
    }
    let wording = ask.wording(of: answers, namingQuestions: project != nil)
    return await propose(wording, answering: answers)
  }

  private func propose(_ text: String, answering answers: [String]?) async -> String {
    await endHold()
    if let replaced = gate.draft { await drafts.withdraw(replaced.id) }
    let draft = gate.propose(text, answering: subject.question(answeredBy: text))
    draftedAnswers = answers
    await drafts.record(
      .init(
        draft: draft,
        session: subject.key,
        turnID: subject.finishedTurn?.id,
        answers: answers,
        draftedAt: .now
      )
    )
    await link.send(.drafted(call, draft))
    await voice.say(exactly: readBack(of: draft))
    return draft.guidanceAfterReadBack
  }

  /// What the voice reads to the person, word for word.
  private func readBack(of draft: InstructionDraft) -> String {
    let opening = draftedAnswers == nil ? "Here’s the instruction." : "Here’s your answer."
    let closing = draft.risk.map {
      "\($0.spokenReason), so it needs you to confirm it’s you. Tap Send on your phone."
    }
    return "\(opening) \(draft.text.asSentence) \(closing ?? "Shall I send it?")"
  }

  private func sendOnSpokenYes() async -> String {
    switch await decisionOnceTranscriptSettles() {
      case .send(let draft):
        return await deliver(draft) ?? Self.alreadyOnItsWay
      case .refused(.notReadOut):
        if let draft = gate.draft { await voice.say(exactly: readBack(of: draft)) }
        return InstructionGate.Refusal.notReadOut.guidanceAfterSpokenYes
      case .refused(.phoneLocked):
        agreedWhileLocked = gate.draft?.id
        return InstructionGate.Refusal.phoneLocked.guidanceAfterSpokenYes
      case .refused(.noPlainYes):
        gate.askAgain()
        return InstructionGate.Refusal.noPlainYes.guidanceAfterSpokenYes
      case .refused(let refusal):
        return refusal.guidanceAfterSpokenYes
    }
  }

  /// Decides on the spoken yes, allowing for the person's words reaching the helper a moment after
  /// the model acts on them.
  private func decisionOnceTranscriptSettles() async -> InstructionGate.Decision {
    let deadline = ContinuousClock.now + timings.transcriptLag
    while gate.decideOnSpokenYes() == .refused(.noPlainYes), ContinuousClock.now < deadline {
      try? await Task.sleep(for: timings.transcriptPoll)
    }
    return gate.decideOnSpokenYes()
  }

  /// Sends the instruction to the session, unless it is on its way there already.
  ///
  /// - Returns: What to tell the model about how it went; `nil` when another go at sending it is
  ///   under way or has succeeded, which reports for itself.
  private func deliver(_ draft: InstructionDraft) async -> String? {
    let (subject, isShared) = (subject, project != nil)
    let request = ReplyRequest(
      session: subject.key,
      turnID: subject.finishedTurn?.id,
      text: draft.text,
      answers: draftedAnswers
    )
    guard await drafts.beginDelivery(of: draft.id) else { return nil }
    let delivery = await sessions.reply(to: request).delivery
    self.delivery = delivery
    guard isDelivered else {
      await drafts.endDelivery(of: draft.id, isDelivered: false)
      await link.send(.notSent(call, draft: draft.id))
      let isQuotable = await isQuotable(subject, isShared: isShared)
      let isPrompt = subject.key.product == .claudeCode && request.answers == nil
      return delivery.fitForVoice(quoting: isQuotable, isFromHooks: isPrompt).guidance
    }
    hasSent = true
    deliveredDrafts.insert(draft.id)
    await drafts.endDelivery(of: draft.id, isDelivered: true)
    latestDelivered = draft.id
    awaited.insert(subject.key)
    if gate.draft?.id == draft.id { gate.clear() }
    await link.send(.sent(call, draft: draft.id))
    return "\(delivery.guidance) \(await turnToNextSession())"
  }

  /// Whether what the session or its hooks wrote may reach the voice.
  private func isQuotable(_ session: SessionSummary, isShared: Bool) async -> Bool {
    guard isShared else { return false }
    return await sessions.hasWorkedOnly(within: session.workingDirectory, session: session.key)
  }

  /// Turns the call to the waiting session it has not yet dealt with that has waited longest,
  /// dropping any draft still unsent. With none waiting, the line stays open a while if a session
  /// is at work on an instruction from this call, and otherwise the call is over.
  ///
  /// - Returns: What to tell the model about where the call stands.
  private func turnToNextSession() async -> String {
    settled[subject.key] = subject.turn
    await withdrawDraft()
    if let next = await nextWaitingSession() { return await turn(to: next) }
    guard !awaited.isEmpty, timings.followUp > .zero else {
      isFinished = true
      return
        "No other session is waiting. Tell the developer in one short sentence and say goodbye."
    }
    await startHold()
    await voice.say(exactly: Self.holdAnnouncement)
    return """
      No other session is waiting, and the line stays open for a little while in case the agent \
      comes straight back with something. The voice is telling the developer so word for word. \
      Reply with nothing more, and say nothing until you are told more. If the developer says \
      goodbye, call end_call.
      """
  }

  /// - Returns: What to tell the model about the session the call now turns to.
  private func turn(to next: SessionSummary) async -> String {
    let isBack = awaited.remove(next.key) != nil || settled[next.key] != nil
    let nextProject = await projects(next)
    (subject, project) = (next, nextProject)
    await link.send(.discussing(call, next.key))
    return isBack
      ? VoiceBriefing.comeback(of: next, sharesProject: nextProject != nil)
      : VoiceBriefing.handover(to: next, sharesProject: nextProject != nil)
  }

  private func withdrawDraft() async {
    let unsent = gate.draft
    gate.clear()
    draftedAnswers = nil
    guard let unsent else { return }
    await drafts.withdraw(unsent.id)
    await link.send(.withdrawn(call, draft: unsent.id))
  }

  private func nextWaitingSession() async -> SessionSummary? {
    await sessions.summaries.longestWaiting { settled[$0.key] != $0.turn }
  }

  private func endCall() async -> String {
    await endHold()
    await withdrawDraft()
    isFinished = true
    return "The call ends in a moment. Say goodbye in one short sentence."
  }
}

// MARK: - Holding the line

extension CallConversation {
  private static let holdAnnouncement = """
    That’s dealt with. I’ll stay on the line for a moment in case the agent comes straight back, \
    so hang up whenever you like.
    """

  private func startHold() async {
    hold?.cancel()
    holdEnds = .now + timings.followUp
    hold = Task { await holdForFollowUp() }
    await reportLull()
  }

  private func endHold() async {
    stop()
    await reportLull()
  }

  /// Gives a person who is still talking the whole wait again.
  private func extendHold() {
    if hold != nil { holdEnds = .now + timings.followUp }
  }

  /// Waits for a session to need the person again, and turns the call to it; once the wait is
  /// over the call is too.
  private func holdForFollowUp() async {
    while ContinuousClock.now < holdEnds {
      try? await Task.sleep(for: timings.followUpPoll)
      guard !Task.isCancelled else { return }
      guard gate.draft == nil, let next = await nextWaitingSession(), !Task.isCancelled else {
        continue
      }
      hold = nil
      await reportLull()
      await voice.instruct(await turn(to: next))
      return
    }
    hold = nil
    await withdrawDraft()
    await reportLull()
    isFinished = true
    await voice.instruct(
      """
      Nothing more has come in. Tell the developer in one short sentence that the phone rings \
      again if the agent needs them, and say goodbye.
      """
    )
    await whenFinished()
  }

  /// Tells the phone why the call is quiet, when that has changed.
  private func reportLull() async {
    let current: CallLull? = isVoiceWorking ? .working : hold == nil ? nil : .holding
    guard current != lull else { return }
    lull = current
    await link.send(.lull(call, current))
  }
}

extension SessionSummary {
  /// What tells one wait of a session from its next.
  fileprivate var turn: String { finishedTurn?.id ?? "" }

  /// What of the agent's words counts toward the risk of `reply`: all of a multiple-choice
  /// question the session is paused on, or else what its last message asks, for a reply that
  /// rests on it.
  fileprivate func question(answeredBy reply: String) -> String? {
    ask?.agentWording ?? finishedTurn?.question(answeredBy: reply)
  }
}

extension [SessionSummary] {
  /// The waiting session that has waited longest, among those `isEligible` admits.
  func longestWaiting(where isEligible: (SessionSummary) -> Bool = { _ in true }) -> SessionSummary?
  {
    filter { $0.status == .waiting && isEligible($0) }
      .min {
        ($0.finishedTurn?.endedAt ?? .distantFuture) < ($1.finishedTurn?.endedAt ?? .distantFuture)
      }
  }
}

extension String {
  /// The text ending as a sentence does, so that what is read out after it starts a new one.
  fileprivate var asSentence: String {
    guard let last, !".!?".contains(last) else { return self }
    return self + "."
  }
}

extension PendingAsk {
  private static let ordinals = ["First", "Second", "Third", "Fourth"]

  /// Everything the agent wrote in asking: each question with its label and choices.
  fileprivate var agentWording: String {
    questions.flatMap { question in
      [question.header, question.question]
        + question.options.flatMap { [$0.label, $0.explanation].compactMap(\.self) }
    }
    .map(\.asSentence)
    .joined(separator: "\n")
  }

  /// The answers as the person sees and hears them: alone for one question, and for several each
  /// under its question's label, or under its place when the agent's words are to be left out.
  fileprivate func wording(of answers: [String], namingQuestions: Bool) -> String {
    guard questions.count > 1 else { return answers.first ?? "" }
    let labels =
      namingQuestions ? questions.map { SecretScan.redact($0.header) } : Self.ordinals
    return zip(labels, answers).map { "\($0): \($1)." }.joined(separator: " ")
  }
}

// MARK: - What the model is told

extension InstructionDraft {
  fileprivate var guidanceAfterReadBack: String {
    needsTap
      ? """
      The phone shows the draft and the voice is reading it word for word, and saying why it takes \
      a tap: \(risk?.spokenReason ?? InstructionRisk.hardToUndo.spokenReason). Only a tap on Send \
      on the phone sends it; a spoken yes will not. Do not repeat the draft, and give no other \
      reason for the tap. Reply with nothing, or with one short sentence if the developer asks \
      something.
      """
      : """
      The phone shows the draft and the voice is reading it word for word, ending with “Shall I \
      send it?”. Do not repeat the draft. Reply with nothing more. When the developer agrees, call \
      send_instruction; if they change it, draft it again with the new wording.
      """
  }
}

extension InstructionRisk {
  /// Why the instruction takes a tap, as the voice says it.
  fileprivate var spokenReason: String {
    switch self {
      case .production: "That one affects production"
      case .hardToUndo: "That one is hard to undo"
      case .unclear: "I can’t tell how risky that one is"
    }
  }
}

extension InstructionGate.Refusal {
  fileprivate var guidanceAfterSpokenYes: String {
    switch self {
      case .nothingDrafted, .draftReplaced:
        "Nothing is drafted. Draft the instruction, or the answers to the agent’s question, first."
      case .needsTap:
        """
        Not sent. A spoken yes is not enough for this instruction, for the reason the voice gave \
        when it read it out: ask the developer to tap Send on the phone, which asks for Face ID.
        """
      case .phoneLocked:
        """
        Not sent yet. The developer agreed, but the phone is locked, and a spoken yes counts only \
        on an unlocked phone. It goes by itself the moment they unlock the phone: there is nothing \
        to tap and nothing to say again. Tell them that in one short sentence, then wait; you will \
        be told when it has gone. Do not draft it or read it out again.
        """
      case .notReadOut:
        """
        Not sent. The developer has not heard the draft yet, so they cannot have agreed to it. The \
        voice is reading it out now. Reply with nothing more; when the developer then agrees, call \
        send_instruction again.
        """
      case .noPlainYes:
        """
        Not sent. The developer has not plainly said yes since the draft was read. If they asked \
        for a change, draft it again with the new wording; otherwise ask them plainly whether to \
        send it.
        """
    }
  }

  fileprivate var guidanceAfterTap: String {
    switch self {
      case .draftReplaced:
        "The developer tapped Send on an earlier draft. Tell them the instruction changed and read the current one again."
      case .needsTap:
        "The developer tapped Send but the phone did not verify them. Ask them to tap Send again and confirm with Face ID."
      case .nothingDrafted, .phoneLocked, .notReadOut, .noPlainYes:
        "The developer tapped Send, but nothing is drafted. Ask what they would like the agent to do."
    }
  }
}

extension Delivery {
  fileprivate var guidance: String {
    switch self {
      case .started:
        "Delivered: the session has started working on it."
      case .queued:
        """
        Queued: the session is busy with other work, and starts on this as soon as that ends. Say \
        so in those terms; do not say it has started.
        """
      case let .refused(refusal, detail):
        """
        Not delivered. \(refusal.failureReason ?? "The session did not take the instruction.") \
        \(detail ?? "") Tell the developer plainly; the draft is still on their phone.
        """
    }
  }

  /// The delivery with the agent's explanation made fit to send to the voice: its secrets taken
  /// out where it may be quoted, and otherwise left out.
  fileprivate func fitForVoice(quoting isQuotable: Bool, isFromHooks: Bool) -> Self {
    guard case let .refused(refusal, detail?) = self else { return self }
    if isQuotable { return .refused(refusal, detail: SecretScan.redact(detail)) }
    return .refused(
      refusal,
      detail: isFromHooks ? "The agent’s hooks turned the instruction down." : nil
    )
  }
}
