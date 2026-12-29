import ArgumentParser
import Foundation

/// The `phoneio` command-line tool.
public enum CommandLineTool {
  /// Parses the process's arguments, runs the command they name, and exits.
  public static func run() async {
    do {
      var command = try PhoneIOCommand.parseAsRoot()
      if var command = command as? any AsyncParsableCommand {
        try await command.run()
      } else {
        try command.run()
      }
    } catch {
      PhoneIOCommand.exit(withError: Explained(error) ?? error)
    }
  }
}

/// An error whose description carries its reason and suggestion too, since only the description is printed.
private struct Explained: LocalizedError {
  let errorDescription: String?

  /// - Returns: `nil` for errors that have nothing to add to their description.
  init?(_ error: any Error) {
    guard let error = error as? any LocalizedError else { return nil }
    let parts = [error.failureReason, error.recoverySuggestion].compactMap(\.self)
    guard let description = error.errorDescription, !parts.isEmpty else { return nil }
    errorDescription = ([description] + parts).joined(separator: " ")
  }
}

struct PhoneIOCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "phoneio",
    abstract: "Answers waiting Claude Code and Codex sessions through the PhoneIO helper.",
    subcommands: [
      Sessions.self, Reply.self, Call.self, Rehearse.self, Transcript.self, Pair.self, Unpair.self,
      Projects.self,
      Leaving.self, Back.self, Away.self, Spending.self, Keys.self, RelayCommand.self,
      Install.self,
      Uninstall.self, Doctor.self
    ]
  )
}
