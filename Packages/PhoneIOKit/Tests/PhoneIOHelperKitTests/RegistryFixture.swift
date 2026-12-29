import Foundation
import PhoneIOCore

@testable import PhoneIOHelperKit

/// A registry with short waits, a recording Codex queue, and shorthand for the events agents send.
struct RegistryFixture {
  static let claude = SessionKey(product: .claudeCode, id: "claude-session")
  static let codex = SessionKey(product: .codex, id: "codex-thread")

  let queue = RecordingCodexQueue()
  let registry: SessionRegistry

  init(outbox: InstructionOutbox = .init()) {
    var timings = SessionRegistry.Timings()
    timings.pollHold = .seconds(5)
    timings.claudeAcknowledgement = .milliseconds(200)
    timings.codexAcknowledgement = .milliseconds(200)
    registry = SessionRegistry(codexQueue: queue, timings: timings, outbox: outbox)
  }

  /// Leaves `key` waiting on a finished turn.
  func finishTurn(_ turnID: String, in key: SessionKey) async {
    let turn = FinishedTurn(id: turnID, answer: "Which database?", endedAt: .now)
    await registry.record(
      [.started(isFresh: true), .becameBusy, .turnFinished(turn), .becameQuiet],
      for: key,
      workingDirectory: "/project"
    )
  }

  func record(_ event: SessionEvent, in key: SessionKey) async {
    await registry.record([event], for: key, workingDirectory: nil)
  }

  /// Starts the mod's request for its next command and waits until the registry holds it.
  func poll(loop: String = "loop-1") async -> Task<CommandPoll, Never> {
    let poll = Task { await registry.nextCommand(forClaudeSession: Self.claude.id, loop: loop) }
    while await registry.heldLoop(forClaudeSession: Self.claude.id) != loop {
      await Task.yield()
    }
    return poll
  }

  func status(of key: SessionKey) async -> SessionStatus? {
    await registry.summaries.first { $0.key == key }?.status
  }
}

/// Stands in for `codex queue`, and can play the thread taking the message.
actor RecordingCodexQueue: CodexQueueing {
  private(set) var messages: [String] = []
  private var onQueue: (@Sendable () async -> Void)?

  func whenQueued(_ action: @escaping @Sendable () async -> Void) {
    onQueue = action
  }

  func queue(_ message: String, thread _: String) async throws {
    messages.append(message)
    await onQueue?()
  }
}
