import ArgumentParser
import Foundation
import PhoneIOCore
import PhoneIOHelperKit

struct Sessions: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Lists the agent sessions the helper is watching."
  )

  func run() async throws {
    let sessions = try await HelperClient().sessions()
    guard !sessions.isEmpty else {
      print(String(localized: "No sessions."))
      return
    }
    for session in sessions {
      print(line(for: session))
    }
  }

  private func line(for session: SessionSummary) -> String {
    "\(session.key)  \(statusName(session.status))  \(session.workingDirectory)"
  }

  private func statusName(_ status: SessionStatus) -> String {
    switch status {
      case .working: String(localized: "working")
      case .waiting: String(localized: "waiting")
      case .idle: String(localized: "idle")
      case .interrupted: String(localized: "interrupted")
    }
  }
}
