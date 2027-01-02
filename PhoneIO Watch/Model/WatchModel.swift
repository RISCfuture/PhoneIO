import Observation
import PhoneIOCore

/// What the watch app shows: the Mac it can call and the call under way.
@Observable
final class WatchModel {
  let pairing: WatchPairing
  let calls: WatchCallController

  init(pairing: WatchPairing = WatchPairing()) {
    self.pairing = pairing
    calls = WatchCallController(pairing: pairing)
  }

  /// Gets ready for calls and for the iPhone's pairing; called once at launch.
  func start() {
    calls.start()
    pairing.start()
  }
}
