import Foundation
import PhoneIOCore
import PushKit

/// Registers for the pushes that make the phone ring and hands each one on.
final class PushRegistration: NSObject, PKPushRegistryDelegate {
  /// Called with the phone's push token whenever the system issues or withdraws one.
  var onToken: (String?) -> Void = { _ in }

  /// Called with each announced call and the block to run once the call is reported to the system.
  var onCall: (CallAnnouncement?, @escaping () -> Void) -> Void = { _, done in done() }

  private let registry = PKPushRegistry(queue: .main)

  private static func announcement(in payload: PKPushPayload) -> CallAnnouncement? {
    guard
      let call = (payload.dictionaryPayload["call"] as? String).flatMap(UUID.init(uuidString:)),
      let caller = payload.dictionaryPayload["caller"] as? String
    else { return nil }
    return CallAnnouncement(call: call, caller: caller)
  }

  func start() {
    registry.delegate = self
    registry.desiredPushTypes = [.voIP]
    onToken(registry.pushToken(for: .voIP)?.hexEncoded)
  }

  /// Gives up the push token, so that nobody can make the phone ring.
  func stop() {
    registry.desiredPushTypes = []
  }

  func pushRegistry(_: PKPushRegistry, didUpdate credentials: PKPushCredentials, for _: PKPushType)
  {
    onToken(credentials.token.hexEncoded)
  }

  func pushRegistry(_: PKPushRegistry, didInvalidatePushTokenFor _: PKPushType) {
    onToken(nil)
  }

  func pushRegistry(
    _: PKPushRegistry,
    didReceiveIncomingVoIPPushWith payload: PKPushPayload,
    metadata _: PKVoIPPushMetadata,
    withCompletionHandler completion: @escaping () -> Void
  ) {
    onCall(Self.announcement(in: payload), completion)
  }
}

extension Data {
  var hexEncoded: String {
    reduce(into: "") { $0 += ($1 < 0x10 ? "0" : "") + String($1, radix: 16) }
  }
}
