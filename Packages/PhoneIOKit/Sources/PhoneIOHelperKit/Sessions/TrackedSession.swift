import Foundation
import PhoneIOCore

/// The helper's record of one live session.
struct TrackedSession: Sendable {
  let key: SessionKey
  private(set) var workingDirectory: String
  private var pendingAsk: PendingAsk?
  private var finishedTurn: FinishedTurn?
  private var isBusy = false
  private var isInterrupted = false

  /// How many instructions the agent holds to start on once its turn ends.
  private var queuedPrompts = 0

  /// Every folder the session has reported working in.
  private var folders: Set<String> = []

  /// Whether the helper watched the session begin with no conversation behind it.
  private var wasSeenStarting = false

  private var hasTakenInEvents = false

  /// The folder that holds all the session's work: the outermost it has worked in, when the rest
  /// lie inside that one. A session that has worked in unrelated folders has none.
  private var home: String? {
    folders.isEmpty ? workingDirectory : folders.first(where: hasStayed(within:))
  }

  private var answerableTurn: FinishedTurn? { home == nil ? nil : finishedTurn }

  /// The question the agent is paused on.
  var ask: PendingAsk? { home == nil ? nil : pendingAsk }

  var status: SessionStatus {
    if ask != nil { return .waiting }
    if isBusy { return .working }
    if isInterrupted { return .interrupted }
    return answerableTurn == nil ? .idle : .waiting
  }

  /// What awaits the person: the question the agent is paused on, or else the turn it finished.
  /// Whether the person stopped the session, which then takes a prompt only from its terminal,
  /// unless it is paused on a question.
  var refusesPrompts: Bool { isInterrupted && ask == nil }

  var awaitedTurn: FinishedTurn? {
    guard status == .waiting else { return nil }
    return ask?.asTurn ?? answerableTurn
  }

  var summary: SessionSummary {
    .init(
      key: key,
      workingDirectory: home ?? workingDirectory,
      status: status,
      finishedTurn: awaitedTurn,
      ask: ask
    )
  }

  init(key: SessionKey, workingDirectory: String = "") {
    self.key = key
    self.workingDirectory = workingDirectory
  }

  /// Takes up a session where a report of it left off.
  init(_ summary: SessionSummary) {
    self.init(key: summary.key)
    move(to: summary.workingDirectory)
    switch summary.status {
      case .working: isBusy = true
      case .waiting: (finishedTurn, pendingAsk) = (summary.finishedTurn, summary.ask)
      case .idle: break
      case .interrupted: isInterrupted = true
    }
  }

  /// Whether every folder the session has worked in is `folder` or lies inside it. What a session
  /// that has been elsewhere says, asks or remembers is withheld from calls, since whether one
  /// folder is shared says nothing about another; a session is reported under the folder that
  /// holds all its work for the same reason.
  func hasStayed(within folder: String) -> Bool {
    folders.allSatisfy { $0.isFolder(within: folder) }
  }

  /// Whether the session was watched from a fresh start and has stayed within `folder`, so that
  /// all it knows comes from there.
  func hasWorkedOnly(within folder: String) -> Bool {
    wasSeenStarting && hasStayed(within: folder)
  }

  /// Notes where the session works now.
  mutating func move(to folder: String) {
    workingDirectory = folder
    folders.insert(folder)
  }

  /// Notes that the agent took an instruction to start on once its turn ends.
  mutating func expectQueuedPrompt() {
    queuedPrompts += 1
  }

  mutating func apply(_ event: SessionEvent) {
    defer { hasTakenInEvents = true }
    switch event {
      case .becameBusy:
        isBusy = true
      case .becameQuiet:
        isBusy = false
      case .turnFinished(let turn):
        // A turn that ends with an instruction queued behind it leaves nothing to answer.
        (finishedTurn, pendingAsk) = (queuedPrompts > 0 ? nil : turn, nil)
        queuedPrompts = max(0, queuedPrompts - 1)
      case .asked(let ask):
        pendingAsk = ask
      case .askSettled:
        pendingAsk = nil
      case .prompted(let isFromPerson, _):
        (finishedTurn, pendingAsk) = (nil, nil)
        if isFromPerson { isInterrupted = false }
      case .stopped:
        (finishedTurn, pendingAsk) = (nil, nil)
        isInterrupted = true
        queuedPrompts = 0
      case .started(let isFresh):
        if isFresh, !hasTakenInEvents { wasSeenStarting = true }
      case .ended:
        break
    }
  }
}
