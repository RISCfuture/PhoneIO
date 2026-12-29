import ArgumentParser
import Foundation
import PhoneIOCore
import PhoneIOHelperKit

struct RelayCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "relay",
    abstract: "Rings the phone through a relay, in place of a push key of your own.",
    discussion: """
      Without --url, the helper uses PhoneIO’s own relay. A relay you host only rings a phone app \
      signed by the team whose push key it holds.
      """
  )

  @Option(help: "The address of a relay you host.", transform: Self.address)
  var url: URL?

  private static func address(_ text: String) throws -> URL {
    guard let url = URL(string: text), url.scheme == "https", url.host() != nil else {
      throw ValidationError(String(localized: "A relay’s address starts with https://."))
    }
    return url
  }

  func run() async throws {
    try await HelperClient().ringThroughRelay(at: url)
    print(
      String(
        localized: "The helper rings through \((url ?? Relay.standard).absoluteString)."
      )
    )
  }
}
