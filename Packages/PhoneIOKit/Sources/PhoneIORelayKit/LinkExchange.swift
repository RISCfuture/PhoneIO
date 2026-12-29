import NIOCore
import PhoneIORelayProtocol

/// Where the two ends of each link meet. The exchange hands what one end says to the other and
/// keeps none of it.
actor LinkExchange {
  /// How many deliveries may wait for an end that is slow to take them.
  private static let backlogLimit = 64

  private let linkLimit: Int
  private var links: [RelayLinkChannel: Link] = [:]
  private var lastSeat = 0

  /// - Parameter linkLimit: How many links may be open at once.
  init(linkLimit: Int) {
    self.linkLimit = linkLimit
  }

  /// Seats one end of a link, in place of whoever held that end before.
  ///
  /// A phone that is replaced leaves its helper waiting for the next. A helper that is replaced
  /// takes its phone with it, since what the two had agreed on is gone. A phone that arrives
  /// first waits for its helper.
  ///
  /// - Returns: The seat, or `nil` when the exchange has no room for another link.
  func join(_ channel: RelayLinkChannel, as role: RelayLinkRole) -> Seat? {
    guard var link = links[channel] ?? (links.count < linkLimit ? Link() : nil) else { return nil }
    lastSeat += 1
    let (deliveries, continuation) = AsyncStream.makeStream(
      of: Delivery.self,
      bufferingPolicy: .bufferingOldest(Self.backlogLimit)
    )
    let end = End(seat: lastSeat, deliveries: continuation)
    switch role {
      case .helper:
        if let replaced = link.helper {
          replaced.deliveries.finish()
          link.phone?.deliveries.finish()
          link.phone = nil
        }
        link.helper = end
      case .phone:
        link.phone?.deliveries.finish()
        link.phone = end
    }
    links[channel] = link
    if let helper = link.helper, let phone = link.phone {
      helper.deliveries.yield(.signal(.joined))
      phone.deliveries.yield(.signal(.joined))
    }
    return Seat(number: lastSeat, channel: channel, role: role, deliveries: deliveries)
  }

  /// Hands a message from one end to the other, if the other is there. An end too far behind to
  /// take it is dropped, since a link with a message missing is no use to either.
  func pass(_ message: ByteBuffer, from seat: Seat) {
    guard let link = links[seat.channel], link.end(seat.role)?.seat == seat.number,
      let other = link.end(seat.role.other)
    else { return }
    if case .dropped = other.deliveries.yield(.message(message)) {
      leave(Seat(number: other.seat, channel: seat.channel, role: seat.role.other))
    }
  }

  /// Gives up a seat, unless someone else has already taken its place.
  func leave(_ seat: Seat) {
    guard var link = links[seat.channel], let end = link.end(seat.role), end.seat == seat.number
    else { return }
    end.deliveries.finish()
    switch seat.role {
      case .helper:
        link.phone?.deliveries.finish()
        link = Link()
      case .phone:
        link.phone = nil
        link.helper?.deliveries.yield(.signal(.left))
    }
    links[seat.channel] = link.isEmpty ? nil : link
  }

  /// What the relay sends one end of a link.
  enum Delivery: Sendable, Equatable {
    case signal(RelayLinkSignal)
    case message(ByteBuffer)
  }

  /// One end's place at a link.
  struct Seat: Sendable {
    fileprivate let number: Int
    fileprivate let channel: RelayLinkChannel
    fileprivate let role: RelayLinkRole

    /// What to send this end; finished when it is to be disconnected.
    let deliveries: AsyncStream<Delivery>

    fileprivate init(
      number: Int,
      channel: RelayLinkChannel,
      role: RelayLinkRole,
      deliveries: AsyncStream<Delivery> = .finished
    ) {
      self.number = number
      self.channel = channel
      self.role = role
      self.deliveries = deliveries
    }
  }

  private struct End {
    let seat: Int
    let deliveries: AsyncStream<Delivery>.Continuation
  }

  private struct Link {
    var helper: End?
    var phone: End?

    var isEmpty: Bool { helper == nil && phone == nil }

    func end(_ role: RelayLinkRole) -> End? {
      switch role {
        case .helper: helper
        case .phone: phone
      }
    }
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

extension AsyncStream {
  fileprivate static var finished: Self {
    Self { $0.finish() }
  }
}
