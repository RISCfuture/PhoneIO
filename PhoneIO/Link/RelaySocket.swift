import Foundation
import PhoneIOCore

/// A connection to the helper through a relay, encrypted from end to end.
final class RelaySocket: LinkSocket {
  let route = LinkRoute.relay

  private let link: PhoneRelayLink

  init(to invitation: PairingInvitation) {
    link = PhoneRelayLink(relay: invitation.linkRelay, secret: LinkSecret(token: invitation.token))
  }

  func open() {
    link.open()
  }

  func establish() async throws {
    try await link.establish()
  }

  func send(_ text: String) async throws {
    try await link.send(text)
  }

  func receive() async throws -> String {
    try await link.receive()
  }

  func ping(onAnswer: @escaping @MainActor () -> Void) {
    Task {
      await link.ping { Task { @MainActor in onAnswer() } }
    }
  }

  func close() {
    link.close()
  }
}
