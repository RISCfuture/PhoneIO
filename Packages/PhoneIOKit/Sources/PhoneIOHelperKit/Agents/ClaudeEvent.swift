import Foundation
import PhoneIOCore

/// A report from the Claude Code mod about its session.
struct ClaudeEvent: Decodable, Sendable {
  let type: Kind
  let sessionID: String
  let workingDirectory: String?
  let state: State?
  let turnID: String?
  let turnEnd: TurnEnd?
  let answer: String?
  let isFromPerson: Bool?
  let isFresh: Bool?
  let text: String?
  let askID: String?
  let questions: [Question]?

  var key: SessionKey { .init(product: .claudeCode, id: sessionID) }

  /// The session events this report amounts to, in order.
  func sessionEvents(at date: Date) -> [SessionEvent] {
    switch type {
      case .sessionStarted:
        [.started(isFresh: isFresh ?? false)]
      case .stateChanged:
        [state == .busy ? .becameBusy : .becameQuiet]
      case .turnCompleted:
        turnCompletionEvents(at: date)
      case .promptSubmitted:
        [.prompted(isFromPerson: isFromPerson ?? true, text: text)]
      case .questionAsked:
        askingEvents(at: date)
      case .questionSettled:
        [.askSettled]
      case .stopped:
        [.stopped]
      case .sessionEnded:
        [.ended]
    }
  }

  private func turnCompletionEvents(at date: Date) -> [SessionEvent] {
    guard let turnID, let turnEnd else { return [] }
    if turnEnd == .aborted { return [.stopped] }
    return [.turnFinished(.init(id: turnID, answer: answer ?? "", endedAt: date))]
  }

  private func askingEvents(at date: Date) -> [SessionEvent] {
    guard let askID, let questions, !questions.isEmpty else { return [] }
    return [.asked(.init(id: askID, questions: questions.map(\.asked), askedAt: date))]
  }

  /// One question of Claude Code's `AskUserQuestion` tool.
  struct Question: Decodable, Sendable {
    let header: String
    let question: String
    let options: [Option]?
    let multiSelect: Bool?

    var asked: PendingAsk.Question {
      .init(
        header: header,
        question: question,
        options: (options ?? []).map { .init(label: $0.label, explanation: $0.description) },
        allowsSeveral: multiSelect ?? false
      )
    }

    struct Option: Decodable, Sendable {
      let label: String
      let description: String?
    }
  }

  enum Kind: String, Sendable {
    case sessionStarted
    case stateChanged
    case turnCompleted
    case promptSubmitted
    case questionAsked
    case questionSettled
    case stopped
    case sessionEnded
  }

  /// Claude Code's `session.state` status.
  enum State: String, Decodable, Sendable {
    case busy
    case waiting
    case idle
  }

  /// Claude Code's reason a turn ended.
  enum TurnEnd: String, Decodable, Sendable {
    case answer
    case aborted
    case refusal
    case error
  }
}

extension ClaudeEvent.Kind: Decodable {}
