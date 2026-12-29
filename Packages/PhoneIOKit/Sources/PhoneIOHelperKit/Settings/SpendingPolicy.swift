/// How much the helper may spend on calls, and what it takes calls to cost.
///
/// The prices are estimates the helper applies to what each call used; OpenAI's bill is the record.
public struct SpendingPolicy: Codable, Sendable, Equatable {
  private static let secondsPerMinute = 60.0
  private static let million = 1_000_000.0

  /// The most to spend on calls in one day, in US dollars; the phone stops ringing once it is reached.
  public var dailyLimitUSD = 5.0

  /// The price of a minute of the voice.
  public var voicePerMinuteUSD = 0.05

  /// The prices of a million tokens of the model behind the voice.
  public var inputPerMillionUSD = 2.0
  public var cachedInputPerMillionUSD = 0.2
  public var outputPerMillionUSD = 10.0

  public init() {}

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    func price(_ key: CodingKeys, default fallback: Double) throws -> Double {
      try container.decodeIfPresent(Double.self, forKey: key) ?? fallback
    }
    let defaults = Self()
    dailyLimitUSD = try price(.dailyLimitUSD, default: defaults.dailyLimitUSD)
    voicePerMinuteUSD = try price(.voicePerMinuteUSD, default: defaults.voicePerMinuteUSD)
    inputPerMillionUSD = try price(.inputPerMillionUSD, default: defaults.inputPerMillionUSD)
    cachedInputPerMillionUSD = try price(
      .cachedInputPerMillionUSD,
      default: defaults.cachedInputPerMillionUSD
    )
    outputPerMillionUSD = try price(.outputPerMillionUSD, default: defaults.outputPerMillionUSD)
  }

  /// What the given use of the voice and of the model behind it comes to, in US dollars.
  public func cost(of usage: CallRecord.Usage) -> Double {
    let freshInput = usage.backend.inputTokens - usage.backend.cachedInputTokens
    let tokens =
      Double(freshInput) * inputPerMillionUSD
      + Double(usage.backend.cachedInputTokens) * cachedInputPerMillionUSD
      + Double(usage.backend.outputTokens) * outputPerMillionUSD
    return Double(usage.voiceSeconds) / Self.secondsPerMinute * voicePerMinuteUSD
      + tokens / Self.million
  }
}
