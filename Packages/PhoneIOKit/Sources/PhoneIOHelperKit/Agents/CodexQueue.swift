public import Foundation

/// Hands a message to a Codex thread, which starts a turn with it once the thread is idle.
public protocol CodexQueueing: Sendable {
  func queue(_ message: String, thread: String) async throws
}

/// Why a message could not be queued for a Codex thread.
enum CodexQueueError: LocalizedError, Equatable {
  case notInstalled
  case failed(status: Int32, output: String)

  var errorDescription: String? {
    String(localized: "Couldn’t queue the message for Codex.", bundle: .module)
  }

  var failureReason: String? {
    switch self {
      case .notInstalled:
        String(localized: "The codex command wasn’t found.", bundle: .module)
      case let .failed(status, output):
        String(
          localized:
            "codex queue exited with status \(status, format: .number.grouping(.never)): \(output)",
          bundle: .module
        )
    }
  }
}

/// Queues messages with the `codex queue` command.
public struct CodexCommandLine: CodexQueueing {
  private static let commandName = "codex"
  private let executable: URL?

  /// - Parameter executable: The `codex` binary; `nil` searches `PATH` and Homebrew's folders.
  public init(executable: URL? = nil) {
    self.executable = executable ?? CommandLineTools.find(Self.commandName)
  }

  public func queue(_ message: String, thread: String) async throws {
    guard let executable else { throw CodexQueueError.notInstalled }
    let output = try await ChildProcess.run(
      executable,
      arguments: ["queue", "--thread=\(thread)", "--message=\(message)"]
    )
    guard output.status == 0 else {
      throw CodexQueueError.failed(
        status: output.status,
        output: output.text.trimmingCharacters(in: .whitespacesAndNewlines)
      )
    }
  }
}
