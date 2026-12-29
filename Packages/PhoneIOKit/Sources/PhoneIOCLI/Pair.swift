import ArgumentParser
import Foundation
import PhoneIOCore
import PhoneIOHelperKit

struct Pair: AsyncParsableCommand {
  private static let linkPath = "link"

  static let configuration = CommandConfiguration(
    abstract: "Shows the code that pairs a phone with this Mac.",
    discussion: """
      Prints a QR code. Scan it with the phone’s camera to open PhoneIO. The phone reaches this \
      Mac through Tailscale when both use it, and through PhoneIO’s relay otherwise.
      """
  )

  @Flag(
    help: "Pair an iOS Simulator on this Mac, which reaches the helper at the loopback address."
  )
  var local = false

  func run() async throws {
    let client = HelperClient()
    let invitation = try await client.invitation(endpoint: try await loopbackEndpoint(of: client))
    print(QRCode(invitation.url.absoluteString).terminalArt)
    print(invitation.url.absoluteString)
  }

  /// The helper's loopback address when pairing a simulator, and `nil` otherwise.
  private func loopbackEndpoint(of client: HelperClient) async throws -> URL? {
    guard local else { return nil }
    return URL(
      string: "ws://127.0.0.1:\(try await client.setupStatus().phoneLinkPort)/\(Self.linkPath)"
    )
  }
}

struct Unpair: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Disconnects the paired phone and withdraws its pairing code.",
    discussion: "Run “phoneio pair” afterwards to pair a phone with a new code."
  )

  func run() async throws {
    try await HelperClient().unpair()
    print(String(localized: "The phone is unpaired. Its old pairing code no longer works."))
  }
}
