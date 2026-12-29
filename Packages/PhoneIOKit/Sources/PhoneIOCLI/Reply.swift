import ArgumentParser
import Foundation
import PhoneIOCore
import PhoneIOHelperKit

struct Reply: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Starts a new turn in a session with your instruction."
  )

  @Option(
    name: .shortAndLong,
    help:
      "The session to answer, as `phoneio sessions` names it. Defaults to the only one waiting.",
    transform: SessionKey.init(argument:)
  )
  var session: SessionKey?

  @Argument(help: "The instruction for the agent.")
  var text: String

  func run() async throws {
    let result = try await HelperClient().reply(.init(session: session, text: text))
    switch result.delivery {
      case .started:
        print(String(localized: "The session started a new turn."))
      case .queued:
        print(
          String(localized: "The instruction is queued; the session hasn’t started on it yet.")
        )
      case let .refused(refusal, detail):
        throw ReplyFailure(refusal: refusal, detail: detail)
    }
  }
}

/// A refused reply, with whatever the agent said about it.
private struct ReplyFailure: LocalizedError {
  let refusal: ReplyRefusal
  let detail: String?

  var errorDescription: String? {
    [refusal.errorDescription, refusal.failureReason, detail, refusal.recoverySuggestion]
      .compactMap(\.self)
      .joined(separator: " ")
  }
}

extension SessionKey {
  /// Reads a session's name from the command line.
  ///
  /// - Throws: `ValidationError` when the text does not name a session.
  init(argument: String) throws {
    guard let key = SessionKey(argument) else {
      throw ValidationError(String(localized: "Name a session as claude:<id> or codex:<id>."))
    }
    self = key
  }
}
