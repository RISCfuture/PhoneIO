import NIOCore
import PhoneIORelayProtocol

/// Where the two ends of each link meet. The exchange hands what one end says to the other and
/// keeps none of it once it is delivered.
actor LinkExchange {
  /// How many deliveries may wait for an end that is slow to take them.
  private static let backlogLimit = 64

  /// How long an end has to take its last deliveries and say goodbye.
  private static let farewell: TimeAmount = .seconds(15)

  private let limits: LinkLimits
  private var links: [RelayLinkChannel: Link] = [:]

  /// Every end whose connection is open, by seat, including those that have lost their place.
  private var ends: [Int: End] = [:]

  /// How many bytes wait for all the ends together.
  private var backlogBytes = 0

  private var lastSeat = 0

  init(limits: LinkLimits) {
    self.limits = limits
  }

  /// Seats one end of a link, in place of whoever held that end before.
  ///
  /// A phone that is replaced leaves its helper waiting for the next. A helper that is replaced
  /// takes its phone with it, since what the two had agreed on is gone. A phone that arrives
  /// first waits for its helper.
  ///
  /// - Parameters:
  ///   - channel: The link to join.
  ///   - role: Which end of the link to take.
  ///   - network: The network the connection comes from.
  ///   - close: Closes the connection after a delay, whatever it is in the middle of.
  /// - Returns: The seat, to be given up with ``leave(_:)``, or `nil` when the exchange has no
  ///   room for another link or the network has its share of connections.
  func join(
    _ channel: RelayLinkChannel,
    as role: RelayLinkRole,
    from network: String,
    closingWith close: @escaping @Sendable (TimeAmount) -> Void
  ) -> Seat? {
    guard hasRoom(for: channel), hasRoom(forNetwork: network) else { return nil }
    lastSeat += 1
    let (deliveries, continuation) = AsyncStream.makeStream(
      of: Delivery.self,
      bufferingPolicy: .bufferingOldest(Self.backlogLimit)
    )
    ends[lastSeat] = End(
      channel: channel,
      role: role,
      network: network,
      deliveries: continuation,
      close: close
    )
    take(role, of: channel, for: lastSeat)
    return Seat(number: lastSeat, deliveries: deliveries)
  }

  /// Hands a message from one end to the other, if the other is there. An end too far behind to
  /// take it is cut off, since a link with a message missing is no use to either.
  func pass(_ message: ByteBuffer, from seat: Seat) {
    guard let end = ends[seat.number], let link = links[end.channel],
      link[end.role] == seat.number, let other = link[end.role.other]
    else { return }
    deliver(.message(message), to: other)
  }

  /// Notes that a delivery no longer waits for the end at `seat`.
  func delivered(_ delivery: Delivery, to seat: Seat) {
    guard ends[seat.number] != nil else { return }
    count(-delivery.byteCount, for: seat.number)
  }

  /// Gives up a seat once its connection is done with. Its place at the link goes too, unless
  /// someone else has already taken it.
  func leave(_ seat: Seat) {
    vacate(seat.number)
    guard let end = ends.removeValue(forKey: seat.number) else { return }
    backlogBytes -= end.backlogBytes
  }

  /// What the relay sends one end of a link.
  enum Delivery: Sendable, Equatable {
    case signal(RelayLinkSignal)
    case message(ByteBuffer)

    fileprivate var byteCount: Int {
      switch self {
        case .signal(let signal): signal.rawValue.utf8.count
        case .message(let message): message.readableBytes
      }
    }
  }

  /// One connection's place at the exchange.
  struct Seat: Sendable {
    fileprivate let number: Int

    /// What to send this end; finished when it is to be disconnected.
    let deliveries: AsyncStream<Delivery>
  }

  private struct End {
    let channel: RelayLinkChannel
    let role: RelayLinkRole
    let network: String
    let deliveries: AsyncStream<Delivery>.Continuation
    let close: @Sendable (TimeAmount) -> Void
    var backlogBytes = 0
  }

  /// The seats that hold the two ends of a link.
  private struct Link {
    private var helper: Int?
    private var phone: Int?

    var isEmpty: Bool { helper == nil && phone == nil }

    subscript(role: RelayLinkRole) -> Int? {
      get {
        switch role {
          case .helper: helper
          case .phone: phone
        }
      }
      set {
        switch role {
          case .helper: helper = newValue
          case .phone: phone = newValue
        }
      }
    }
  }
}

// MARK: - Places

extension LinkExchange {
  private func hasRoom(for channel: RelayLinkChannel) -> Bool {
    links[channel] != nil || links.count < limits.openLinks
  }

  private func hasRoom(forNetwork network: String) -> Bool {
    ends.values.count { $0.network == network } < limits.connectionsPerNetwork
  }

  private func take(_ role: RelayLinkRole, of channel: RelayLinkChannel, for seat: Int) {
    var link = links[channel] ?? Link()
    if let replaced = link[role] {
      dismiss(replaced)
      if role == .helper, let phone = link[.phone] {
        dismiss(phone)
        link[.phone] = nil
      }
    }
    link[role] = seat
    links[channel] = link
    if let other = link[role.other] {
      deliver(.signal(.joined), to: seat)
      deliver(.signal(.joined), to: other)
    }
  }

  /// Takes an end's place away, if it still has one, and tells the other end.
  private func vacate(_ seat: Int) {
    guard let end = ends[seat], var link = links[end.channel], link[end.role] == seat else {
      return
    }
    dismiss(seat)
    link[end.role] = nil
    if end.role == .helper, let phone = link[.phone] {
      dismiss(phone)
      link[.phone] = nil
    }
    links[end.channel] = link.isEmpty ? nil : link
    if let helper = link[.helper] { deliver(.signal(.left), to: helper) }
  }

  /// Disconnects an end once it has taken what waits for it, or has had long enough to.
  private func dismiss(_ seat: Int) {
    ends[seat]?.deliveries.finish()
    ends[seat]?.close(Self.farewell)
  }
}

// MARK: - Backlogs

extension LinkExchange {
  /// The end with the most waiting for it.
  private var furthestBehind: Int? {
    ends.max { $0.value.backlogBytes < $1.value.backlogBytes }?.key
  }

  /// Puts a delivery in an end's backlog, and cuts off whichever end that leaves too far behind.
  private func deliver(_ delivery: Delivery, to seat: Int) {
    guard let end = ends[seat] else { return }
    count(delivery.byteCount, for: seat)
    if case .dropped = end.deliveries.yield(delivery) {
      cutOff(seat)
    } else if end.backlogBytes + delivery.byteCount > limits.backlogBytes {
      cutOff(seat)
    } else if backlogBytes > limits.totalBacklogBytes, let furthestBehind {
      cutOff(furthestBehind)
    }
  }

  private func count(_ bytes: Int, for seat: Int) {
    ends[seat]?.backlogBytes += bytes
    backlogBytes += bytes
  }

  /// Closes an end's connection at once, which frees what waits for it.
  private func cutOff(_ seat: Int) {
    ends[seat]?.close(.zero)
    vacate(seat)
  }
}

extension RelayLinkRole {
  fileprivate var other: Self {
    switch self {
      case .helper: .phone
      case .phone: .helper
    }
  }
}
