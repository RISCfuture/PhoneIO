import ArgumentParser
import Foundation
import PhoneIOHelperKit

struct Spending: AsyncParsableCommand {
  private static let secondsPerMinute = 60.0

  static let configuration = CommandConfiguration(
    abstract: "Shows what today’s calls used and roughly cost, against the daily limit.",
    discussion: """
      The cost is the helper’s estimate from the voice minutes and the tokens each call used. \
      OpenAI’s bill is the record.
      """
  )

  func run() async throws {
    let summary = try await HelperClient().spending()
    let minutes = Double(summary.usage.voiceSeconds) / Self.secondsPerMinute
    let (cost, limit) = (summary.estimatedCostUSD, summary.dailyLimitUSD)
    print(
      String(
        localized: """
          Today: \(minutes, format: .number.precision(.fractionLength(1))) minutes of voice, \
          \(summary.usage.backend.inputTokens) input and \(summary.usage.backend.outputTokens) \
          output tokens of thinking.
          Roughly \(cost, format: .currency(code: "USD")) of the \
          \(limit, format: .currency(code: "USD")) daily limit.
          """
      )
    )
    if !summary.allowsCalls {
      print(
        String(localized: "The limit is reached, so PhoneIO will not place calls until tomorrow.")
      )
    }
  }
}
