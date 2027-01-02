import Foundation

extension PairingInvitation {
  private static let watchContextKey = "pairing"

  /// The pairing as the iPhone app shares it with the watch app.
  public var watchContext: [String: Any] {
    (try? JSONEncoder().encode(self)).map { [Self.watchContextKey: $0] } ?? [:]
  }

  /// Reads the pairing the iPhone app shared; `nil` when it shared none.
  public init?(watchContext: [String: Any]) {
    guard let data = watchContext[Self.watchContextKey] as? Data,
      let invitation = try? JSONDecoder().decode(Self.self, from: data)
    else { return nil }
    self = invitation
  }
}
