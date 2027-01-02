import OSLog
public import PhoneIOCore

/// The helper's end of the connection to the paired phone, and to the watch that shares its
/// pairing.
///
/// One of each is connected at a time; a new connection replaces the previous one from the same
/// handset.
public actor PhoneLink {
  private static let log = Logger(subsystem: "codes.tim.PhoneIO.Helper", category: "link")

  /// Everything the handsets send, across connections.
  nonisolated public let arrivals: AsyncStream<(message: PhoneMessage, handset: Handset)>

  /// Yields each time a connected handset drops off.
  nonisolated let departures: AsyncStream<Handset>

  private let incoming: AsyncStream<(message: PhoneMessage, handset: Handset)>.Continuation
  private let departing: AsyncStream<Handset>.Continuation
  private let connected = Broadcast(false)
  private var handsets: [Handset: Connection] = [:] {
    didSet { connected.send(isConnected) }
  }
  private var latestConnection = 0

  /// Whether a phone is connected.
  public var isConnected: Bool { isConnected(.phone) }

  /// Creates a link with nothing connected.
  public init() {
    (arrivals, incoming) = AsyncStream.makeStream()
    (departures, departing) = AsyncStream.makeStream()
  }

  /// Whether a phone is connected, now and each time that changes.
  nonisolated public func connections() -> AsyncStream<Bool> {
    connected.updates()
  }

  func isConnected(_ handset: Handset) -> Bool {
    handsets[handset] != nil
  }

  /// Sends a message to every connected handset.
  ///
  /// - Returns: Whether one was connected to receive it.
  @discardableResult
  public func send(_ message: HelperMessage) -> Bool {
    handsets.values.forEach { $0.outgoing.yield(message) }
    return !handsets.isEmpty
  }

  /// Sends a message to one handset, if it is connected.
  func send(_ message: HelperMessage, to handset: Handset) {
    handsets[handset]?.outgoing.yield(message)
  }

  /// Registers a newly connected handset.
  ///
  /// - Returns: The connection's identity and the messages to write to it.
  func connect(as handset: Handset = .phone) -> (id: Int, outgoing: AsyncStream<HelperMessage>) {
    handsets[handset]?.outgoing.finish()
    let (stream, continuation) = AsyncStream<HelperMessage>.makeStream()
    latestConnection += 1
    handsets[handset] = Connection(id: latestConnection, outgoing: continuation)
    return (latestConnection, stream)
  }

  func disconnect(_ id: Int) {
    guard let handset = handsets.first(where: { $0.value.id == id })?.key else { return }
    handsets.removeValue(forKey: handset)?.outgoing.finish()
    departing.yield(handset)
  }

  /// Closes the connection to every handset that is connected.
  func dropPhone() {
    handsets.values.forEach { $0.outgoing.finish() }
    handsets = [:]
  }

  /// Hands on a message from a handset, skipping one that this version of the helper can’t read.
  func receive(_ text: String, from handset: Handset = .phone) {
    guard let message = try? PhoneLinkCoding.decode(PhoneMessage.self, from: text) else {
      Self.log.notice("Skipped a message from the phone that this version can’t read.")
      return
    }
    incoming.yield((message, handset))
  }

  private struct Connection {
    let id: Int
    let outgoing: AsyncStream<HelperMessage>.Continuation
  }
}
