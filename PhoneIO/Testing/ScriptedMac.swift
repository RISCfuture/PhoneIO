import Foundation
import PhoneIOCore

/// A Mac that acts out a script, remembering what has happened from one connection to the next.
final class ScriptedMac {
  private static let draftDelay: Duration = .seconds(2)
  private static let slowConfirmation: Duration = .seconds(6)

  /// How long an attempt to reach a Mac that is out of reach takes to fail, once the phone has
  /// tried before.
  private static let laterFailureDelay: Duration = .seconds(2)

  private let script: LaunchOptions.Script
  private var sessions: [SessionSummary]
  private var subject: SessionKey?
  private var connectionCount = 0
  private var hasDroppedCall = false

  private var isFirstConnection: Bool { connectionCount == 1 }

  /// Whether the connection the phone last asked for can be made.
  private var isReachable: Bool {
    switch script.mac {
      case .unpaired, .connected: true
      case .unreachable: false
      case .lost: isFirstConnection
      case .returning: connectionCount != 2
    }
  }

  private var dropsAfterReporting: Bool {
    isFirstConnection && [.lost, .returning].contains(script.mac)
  }

  init(_ script: LaunchOptions.Script) {
    self.script = script
    sessions = script.sessions == .several ? SampleData.sessions : []
  }

  func openSocket() -> any LinkSocket {
    connectionCount += 1
    guard isReachable else {
      return UnreachableHelper(failingAfter: isFirstConnection ? .zero : Self.laterFailureDelay)
    }
    return ScriptedHelper { [self] in respond(to: $0, over: $1) }
  }

  private func respond(to message: PhoneMessage, over helper: ScriptedHelper) {
    switch message {
      case .registered: reportSessions(over: helper)
      case .callRequested(_, let subject): self.subject = subject ?? sessions.waiting.first?.key
      case .offered(let call, _): takeCall(call, over: helper)
      case let .sendTapped(call, draft, _): receiveTap(on: draft, in: call, over: helper)
      case .answered, .ended, .unlocked, .joined, .spoke: break
    }
  }

  private func reportSessions(over helper: ScriptedHelper) {
    helper.tell(.sessions(sessions))
    if dropsAfterReporting { helper.close() }
  }

  private func takeCall(_ call: CallID, over helper: ScriptedHelper) {
    switch script.call {
      case .conversing: connect(call, over: helper)
      case .drafting, .redrafting, .confirmingSlowly, .dropping:
        converse(in: call, drafting: SampleData.draft, over: helper)
      case .draftingRisky: converse(in: call, drafting: SampleData.riskyDraft, over: helper)
      case .draftingLong: converse(in: call, drafting: SampleData.longDraft, over: helper)
      case .connecting: break
      case .failing: helper.tell(.cancelled(call, .voiceUnavailable))
    }
  }

  private func converse(
    in call: CallID,
    drafting draft: InstructionDraft,
    over helper: ScriptedHelper
  ) {
    connect(call, over: helper)
    Task {
      try? await Task.sleep(for: Self.draftDelay)
      helper.tell(.drafted(call, draft))
    }
  }

  private func connect(_ call: CallID, over helper: ScriptedHelper) {
    if let subject { helper.tell(.discussing(call, subject)) }
    helper.tell(.connected(call, sdp: ""))
  }

  private func receiveTap(
    on draft: InstructionDraft.ID,
    in call: CallID,
    over helper: ScriptedHelper
  ) {
    switch script.call {
      case .redrafting: replace(draft, in: call, over: helper)
      case .dropping where !hasDroppedCall:
        hasDroppedCall = true
        helper.close()
      case .confirmingSlowly:
        Task {
          try? await Task.sleep(for: Self.slowConfirmation)
          deliver(draft, in: call, over: helper)
        }
      default: deliver(draft, in: call, over: helper)
    }
  }

  private func replace(
    _ draft: InstructionDraft.ID,
    in call: CallID,
    over helper: ScriptedHelper
  ) {
    if draft == SampleData.secondDraft.id {
      helper.tell(.withdrawn(call, draft: draft))
    } else {
      helper.tell(.drafted(call, SampleData.secondDraft))
      helper.tell(.sent(call, draft: draft))
    }
  }

  private func deliver(
    _ draft: InstructionDraft.ID,
    in call: CallID,
    over helper: ScriptedHelper
  ) {
    helper.tell(.sent(call, draft: draft))
    sessions = sessions.map { $0.key == subject ? $0.atWork : $0 }
    helper.tell(.sessions(sessions))
    turnToNextSession(in: call, over: helper)
  }

  private func turnToNextSession(in call: CallID, over helper: ScriptedHelper) {
    guard let next = sessions.waiting.first?.key else { return }
    subject = next
    helper.tell(.discussing(call, next))
  }
}

extension SessionSummary {
  /// The session once it has begun a new turn.
  fileprivate var atWork: Self {
    Self(key: key, workingDirectory: workingDirectory, status: .working, finishedTurn: nil)
  }
}
