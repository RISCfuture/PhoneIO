import Foundation
import PhoneIOCore

/// A connection to the helper by whichever way gets there: straight to the Mac when the pairing
/// names an address for it, and through the relay otherwise.
///
/// The direct way is tried first and given a moment to itself, so a phone that can reach its Mac
/// doesn't go through the relay.
final class RacingSocket: LinkSocket {
  private static let directHeadStart: Duration = .seconds(1)

  private let direct: (any LinkSocket)?
  private let relay: any LinkSocket
  private var winner: (any LinkSocket)?

  /// Ends the wait for either way to get there.
  private var giveUp: () -> Void = {}

  var route: LinkRoute { winner?.route ?? .relay }

  convenience init(to invitation: PairingInvitation) {
    self.init(
      direct: invitation.endpoint.map { HelperSocket(to: $0, token: invitation.token) },
      relay: RelaySocket(to: invitation)
    )
  }

  init(direct: (any LinkSocket)?, relay: any LinkSocket) {
    self.direct = direct
    self.relay = relay
  }

  func open() {
    (direct ?? relay).open()
  }

  func establish() async throws {
    guard let direct else {
      try await relay.establish()
      winner = relay
      return
    }
    let (arrivals, arrival) = AsyncStream.makeStream(of: LinkRoute?.self)
    giveUp = { arrival.finish() }
    let headStart = Task { try? await Task.sleep(for: Self.directHeadStart) }
    Task {
      let isThere = (try? await direct.establish()) != nil
      if !isThere { headStart.cancel() }
      arrival.yield(isThere ? .direct : nil)
    }
    Task {
      await headStart.value
      guard winner == nil else { return }
      relay.open()
      arrival.yield((try? await relay.establish()) != nil ? .relay : nil)
    }
    var failures = 0
    for await arrived in arrivals {
      guard let arrived else {
        failures += 1
        if failures == 2 { throw URLError(.cannotConnectToHost) }
        continue
      }
      let (first, other) = arrived == .direct ? (direct, relay) : (relay, direct)
      winner = first
      other.close()
      return
    }
    throw URLError(.cannotConnectToHost)
  }

  func send(_ text: String) async throws {
    try await established().send(text)
  }

  func receive() async throws -> String {
    try await established().receive()
  }

  func ping(onAnswer: @escaping @MainActor () -> Void) {
    winner?.ping(onAnswer: onAnswer)
  }

  func close() {
    direct?.close()
    relay.close()
    giveUp()
  }

  private func established() throws -> any LinkSocket {
    guard let winner else { throw URLError(.notConnectedToInternet) }
    return winner
  }
}
