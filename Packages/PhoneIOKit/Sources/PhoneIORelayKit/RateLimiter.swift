public import Foundation

/// Counts each caller's requests in fixed windows of time, and says when one has had its share.
///
/// The counts live in memory, so they hold only while one relay process serves every request,
/// and they take a fixed amount of it however many callers there are. Each caller is counted
/// in a few of a set number of places, chosen by hashes that are seeded afresh in every
/// process, and is admitted while any of its places has room. Callers that land on the same
/// places share a count, which can turn one away early but never admits one past its limit.
public actor RateLimiter {
  /// How many places a limiter counts in unless told otherwise.
  public static let standardPlaceCount = 1 << 17

  private static let placesPerCaller = 2

  private let limit: Int
  private let window: TimeInterval
  private let placeCount: Int
  private var counts: [Int]

  /// Which window ``counts`` holds, numbered from the start of 1970.
  private var countedWindow: Int?

  /// - Parameters:
  ///   - limit: How many requests one caller may make in a window.
  ///   - window: The length of a window, in seconds.
  ///   - placeCount: How many places to count in, of which each caller has a few.
  public init(limit: Int, window: TimeInterval, placeCount: Int = standardPlaceCount) {
    precondition(window > 0 && placeCount > 0, "A limiter needs a window and somewhere to count.")
    self.limit = limit
    self.window = window
    self.placeCount = placeCount
    counts = Array(repeating: 0, count: placeCount * Self.placesPerCaller)
  }

  /// Counts a request, unless the caller has reached the limit.
  ///
  /// - Returns: Whether the request may go ahead.
  public func admits(_ caller: String, at now: Date) -> Bool {
    startOver(ifWindowEndedBy: now)
    let places = places(for: caller)
    guard places.contains(where: { counts[$0] < limit }) else { return false }
    for place in places { counts[place] += 1 }
    return true
  }

  /// Takes back a request that ``admits(_:at:)`` counted, as when it turned out not to concern
  /// the caller it was counted against.
  ///
  /// - Parameters:
  ///   - caller: Whom the request was counted against.
  ///   - time: When the request was counted; nothing is taken back once its window is over.
  public func uncount(_ caller: String, countedAt time: Date) {
    guard windowNumber(at: time) == countedWindow else { return }
    for place in places(for: caller) where counts[place] > 0 { counts[place] -= 1 }
  }

  private func places(for caller: String) -> [Int] {
    (0..<Self.placesPerCaller).map { row in
      var hasher = Hasher()
      hasher.combine(row)
      hasher.combine(caller)
      return row * placeCount + Int(UInt(bitPattern: hasher.finalize()) % UInt(placeCount))
    }
  }

  private func startOver(ifWindowEndedBy now: Date) {
    let current = windowNumber(at: now)
    guard current != countedWindow else { return }
    counts = Array(repeating: 0, count: counts.count)
    countedWindow = current
  }

  private func windowNumber(at time: Date) -> Int {
    Int((time.timeIntervalSince1970 / window).rounded(.down))
  }
}

/// The relay's limits on how often it may be asked for each thing.
public struct RelayLimits: Sendable {
  /// Limits generous enough for a person's own use, and too tight to pester a phone with.
  public static var standard: Self {
    .init(
      registrations: RateLimiter(limit: 60, window: PushLimits.hour),
      rings: .hourly(30),
      notices: .hourly(120),
      links: .standard
    )
  }

  /// Grants, counted by the network that asks.
  public let registrations: RateLimiter

  public let rings: PushLimits
  public let notices: PushLimits
  public let links: LinkLimits

  public init(
    registrations: RateLimiter,
    rings: PushLimits,
    notices: PushLimits,
    links: LinkLimits = .standard
  ) {
    self.registrations = registrations
    self.rings = rings
    self.notices = notices
    self.links = links
  }
}

/// The relay's limits on the links it carries between helpers and phones.
public struct LinkLimits: Sendable {
  /// Room for a call's messages and a phone that keeps trying an absent Mac, and too little to
  /// carry anything else through the relay.
  public static var standard: Self {
    .init(
      joins: RateLimiter(limit: 1_200, window: PushLimits.hour),
      openLinks: 10_000,
      messageBytes: 1 << 20,
      bytesPerMinute: 8 << 20
    )
  }

  /// Connections, counted by the network that makes them.
  public let joins: RateLimiter

  /// How many links may be open at once.
  public let openLinks: Int

  /// The longest message one end may send the other.
  public let messageBytes: Int

  /// How much one end may send the other in a minute.
  public let bytesPerMinute: Int

  public init(joins: RateLimiter, openLinks: Int, messageBytes: Int, bytesPerMinute: Int) {
    self.joins = joins
    self.openLinks = openLinks
    self.messageBytes = messageBytes
    self.bytesPerMinute = bytesPerMinute
  }
}

/// The relay's limits on one kind of push.
public struct PushLimits: Sendable {
  fileprivate static let hour: TimeInterval = 60 * 60

  /// How many times one token's share a network may ask for, since several people's Macs may
  /// share a network.
  private static let tokenSharesPerNetwork = 4

  /// Pushes counted by the token they go to.
  public let perToken: RateLimiter

  /// Pushes counted by the network that asks for them, whether or not they are sent.
  public let perNetwork: RateLimiter

  public init(perToken: RateLimiter, perNetwork: RateLimiter) {
    self.perToken = perToken
    self.perNetwork = perNetwork
  }

  /// - Parameter limit: How many pushes one token may be sent in an hour.
  public static func hourly(_ limit: Int) -> Self {
    .init(
      perToken: RateLimiter(limit: limit, window: hour),
      perNetwork: RateLimiter(limit: limit * tokenSharesPerNetwork, window: hour)
    )
  }
}
