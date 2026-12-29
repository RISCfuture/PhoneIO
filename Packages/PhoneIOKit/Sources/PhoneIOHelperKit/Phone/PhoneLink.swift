import OSLog
public import PhoneIOCore

/// The helper's end of the connection to the paired phone.
///
/// One phone is connected at a time; a new connection replaces the previous one.
public actor PhoneLink {
  private static let log = Logger(subsystem: "codes.tim.PhoneIO.Helper", category: "link")

  /// Everything the phone sends, across connections.
  nonisolated public let messages: AsyncStream<PhoneMessage>

  /// Yields each time the connected phone drops off.
  nonisolated let departures: AsyncStream<Void>

  private let incoming: AsyncStream<PhoneMessage>.Continuation
  private let departing: AsyncStream<Void>.Continuation
  private let connected = Broadcast(false)
  private var connection: Connection? {
    didSet { connected.send(isConnected) }
  }

  /// Whether a phone is connected.
  public var isConnected: Bool { connection != nil }

  /// Creates a link with no phone connected.
  public init() {
    (messages, incoming) = AsyncStream.makeStream()
    (departures, departing) = AsyncStream.makeStream()
  }

  /// Whether a phone is connected, now and each time that changes.
  nonisolated public func connections() -> AsyncStream<Bool> {
    connected.updates()
  }

  /// Sends a message to the phone.
  ///
  /// - Returns: Whether a phone was connected to receive it.
  @discardableResult
  public func send(_ message: HelperMessage) -> Bool {
    guard let connection else { return false }
    connection.outgoing.yield(message)
    return true
  }

  /// Registers a newly connected phone.
  ///
  /// - Returns: The connection's identity and the messages to write to it.
  func connect() -> (id: Int, outgoing: AsyncStream<HelperMessage>) {
    connection?.outgoing.finish()
    let (stream, continuation) = AsyncStream<HelperMessage>.makeStream()
    let id = (connection?.id ?? 0) + 1
    connection = Connection(id: id, outgoing: continuation)
    return (id, stream)
  }

  func disconnect(_ id: Int) {
    guard connection?.id == id else { return }
    connection?.outgoing.finish()
    connection = nil
    departing.yield()
  }

  /// Closes the connection to the phone, if one is connected.
  func dropPhone() {
    connection?.outgoing.finish()
    connection = nil
  }

  /// Hands on a message from the phone, skipping one that this version of the helper can’t read.
  func receive(_ text: String) {
    guard let message = try? PhoneLinkCoding.decode(PhoneMessage.self, from: text) else {
      Self.log.notice("Skipped a message from the phone that this version can’t read.")
      return
    }
    incoming.yield(message)
  }

  private struct Connection {
    let id: Int
    let outgoing: AsyncStream<HelperMessage>.Continuation
  }
}
