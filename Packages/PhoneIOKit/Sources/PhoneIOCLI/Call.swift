import ArgumentParser
import Foundation
import PhoneIOCore
import PhoneIOHelperKit

struct Call: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Rings the paired phone and prints what is said.",
    discussion: """
      The call is about the session that is waiting for an answer. With none waiting, or several, \
      it is a test call unless --session names one.
      """
  )

  @Option(
    name: .shortAndLong,
    help: "The session to call about, as `phoneio sessions` names it.",
    transform: SessionKey.init(argument:)
  )
  var session: SessionKey?

  func run() async throws {
    let client = HelperClient()
    switch try await client.placeCall(about: session) {
      case .ringing(let call):
        print(String(localized: "Ringing the phone…"))
        try await client.follow(call)
      case .failed(let reason):
        throw CallFailure(reason: reason)
    }
  }
}

struct Rehearse: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Places a call the Mac answers itself, speaking your lines for you.",
    discussion: """
      For trying the voice agent without a phone. Each line is spoken once the agent has finished \
      talking. The call is real in every other way: it is billed, and an instruction you confirm \
      in it reaches the session.
      """
  )

  @Option(
    name: .shortAndLong,
    help: "The session to call about, as `phoneio sessions` names it.",
    transform: SessionKey.init(argument:)
  )
  var session: SessionKey?

  @Flag(help: "Behaves as a call answered on a locked phone.")
  var locked = false

  @Argument(help: "What to say, a line for each turn.")
  var lines: [String] = []

  func run() async throws {
    let client = HelperClient()
    switch try await client.rehearse(about: session, lines: lines, isPhoneLocked: locked) {
      case .ringing(let call): try await client.follow(call)
      case .failed(let reason): throw CallFailure(reason: reason)
    }
  }
}

extension HelperClient {
  private static let pollInterval: Duration = .milliseconds(500)

  /// Prints the call's transcript as it grows, until the call ends.
  fileprivate func follow(_ call: CallID) async throws {
    var printer = TranscriptPrinter()
    while let record = try await latestCall(), record.id == call {
      printer.print(record.transcript)
      if record.outcome != nil {
        print(record.ending)
        return
      }
      try await Task.sleep(for: Self.pollInterval)
    }
  }
}

struct Transcript: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Prints what was said in the latest call."
  )

  func run() async throws {
    guard let record = try await HelperClient().latestCall() else {
      print(String(localized: "No calls yet."))
      return
    }
    var printer = TranscriptPrinter()
    printer.print(record.transcript)
    print(record.ending)
  }
}

/// Prints a growing transcript without repeating what it has already printed.
struct TranscriptPrinter {
  private var printedLengths: [Int] = []

  private static func label(for speaker: CallRecord.Speaker) -> String {
    switch speaker {
      case .agent: "PhoneIO"
      case .person: String(localized: "You")
    }
  }

  /// Prints the lines, or the parts of lines, that are new since the last call.
  mutating func print(_ lines: [CallRecord.Line]) {
    for (index, line) in lines.enumerated() {
      if index >= printedLengths.count {
        printedLengths.append(0)
        Swift.print("\n\(Self.label(for: line.speaker)): ", terminator: "")
      }
      Swift.print(line.text.dropFirst(printedLengths[index]), terminator: "")
      printedLengths[index] = line.text.count
    }
    unsafe fflush(stdout)
  }
}

extension CallRecord {
  /// What the call drafted, what became of it and how the call ended, a line each.
  fileprivate var ending: String {
    ([""]
      + [draft?.sentence, delivery?.sentence, outcome?.sentence, usage.sentence].compactMap(\.self))
      .joined(separator: "\n")
  }
}

extension CallRecord.Usage {
  fileprivate var sentence: String {
    String(
      localized: """
        Used \(voiceSeconds) seconds of voice, and \(backend.inputTokens) input tokens \
        (\(backend.cachedInputTokens) of them cached) and \(backend.outputTokens) output tokens of \
        thinking.
        """
    )
  }
}

extension InstructionDraft {
  fileprivate var sentence: String {
    String(localized: "Drafted instruction: “\(text)”")
  }
}

extension Delivery {
  fileprivate var sentence: String {
    switch self {
      case .started: String(localized: "The session started a new turn with it.")
      case .queued: String(localized: "The instruction is queued for the session.")
      case let .refused(refusal, _):
        String(
          localized: "The session did not take it: \(refusal.failureReason ?? refusal.rawValue)"
        )
    }
  }
}

extension CallRecord.Outcome {
  /// How the call ended, as a sentence.
  fileprivate var sentence: String {
    switch self {
      case .ended(let ending):
        String(localized: "The call ended on the phone (\(ending.rawValue)).")
      case .cancelled(let reason):
        String(localized: "The helper ended the call (\(reason.rawValue)).")
      case .failed(let reason): String(localized: "The call failed: \(reason)")
    }
  }
}

private struct CallFailure: LocalizedError {
  let reason: String

  var errorDescription: String? { reason }
}
