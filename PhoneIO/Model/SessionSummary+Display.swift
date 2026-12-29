import Foundation
import PhoneIOCore

extension SessionSummary {
  /// The name of the project folder the session works in.
  var projectName: String { URL(filePath: workingDirectory).lastPathComponent }

  /// When the session began waiting for the person, if it is waiting.
  var waitingSince: Date? { status == .waiting ? finishedTurn?.endedAt : nil }
}

extension SessionStatus {
  /// What the session was doing when the Mac was last heard from.
  var pastDescription: String {
    switch self {
      case .working: String(localized: "Was working")
      case .waiting: String(localized: "Was waiting")
      case .idle: String(localized: "Was idle")
      case .interrupted: String(localized: "Was stopped")
    }
  }
}

extension AgentProduct {
  /// The product's name, which is the same in every language.
  var name: String {
    switch self {
      case .claudeCode: "Claude Code"
      case .codex: "Codex"
    }
  }
}

extension [SessionSummary] {
  /// The sessions waiting for the person, the one that has waited longest first, which is the
  /// order a call takes them in.
  var waiting: Self {
    filter { $0.status == .waiting }
      .sorted { ($0.waitingSince ?? .distantFuture) < ($1.waitingSince ?? .distantFuture) }
  }

  var notWaiting: Self { filter { $0.status != .waiting } }

  /// The waiting session, when there is exactly one.
  var onlyWaiting: SessionSummary? { waiting.count == 1 ? waiting.first : nil }

  subscript(key key: SessionKey?) -> SessionSummary? { first { $0.key == key } }
}
