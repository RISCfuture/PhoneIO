import Foundation

/// What a test run asks of the app at launch, through its arguments and environment; release builds
/// take no notice of either.
struct LaunchOptions {
  private static let testArgument = "-uiTesting"

  /// A pairing link to open as though the person had scanned it and agreed, from
  /// `PHONEIO_PAIRING_LINK`.
  private(set) var pairingLink: URL?

  /// Whether to call the agent at once, from `PHONEIO_CALL_ON_LAUNCH=1`.
  private(set) var callsOnLaunch = false

  /// The stand-ins a UI test runs against; `nil` when the app uses the real services.
  private(set) var script: Script?

  init(
    arguments: [String] = ProcessInfo.processInfo.arguments,
    environment: [String: String] = ProcessInfo.processInfo.environment
  ) {
    #if DEBUG
      pairingLink = environment["PHONEIO_PAIRING_LINK"].flatMap(URL.init(string:))
      callsOnLaunch = environment["PHONEIO_CALL_ON_LAUNCH"] == "1"
      if arguments.contains(Self.testArgument) { script = Script(environment: environment) }
    #endif
  }

  /// The state of the world a UI test or preview plays out in, with no network, microphone or
  /// Face ID.
  ///
  /// A UI test launches with `-uiTesting` and sets:
  /// - `PHONEIO_MAC`: `unpaired`, `connected`, `unreachable`, `lost` or `returning`.
  /// - `PHONEIO_SESSIONS`: `several` or `none`.
  /// - `PHONEIO_CALL`: `conversing`, `drafting`, `draftingRisky`, `draftingLong`, `redrafting`,
  ///   `confirmingSlowly`, `dropping`, `connecting` or `failing`.
  /// - `PHONEIO_AUTHENTICATION`: `succeeds` or `failsOnce`, which decides whether an instruction
  ///   that needs Face ID is sent on the first tap.
  /// - `PHONEIO_MICROPHONE=denied`: the person has kept the app from hearing them.
  /// - `PHONEIO_NOTIFICATIONS=denied`: the person has kept the app from showing notifications.
  /// - `PHONEIO_ASKS_CRASH_REPORTS=1`: asks whether to send crash reports.
  struct Script {
    var mac: Mac = .unpaired
    var sessions: Sessions = .several
    var call: Call = .drafting
    var authentication: Authentication = .succeeds
    var isMicrophoneDenied = false
    var areNotificationsDenied = false
    var asksAboutCrashReports = false

    enum Mac: String {
      case unpaired
      case connected
      case unreachable

      /// Reports its sessions, then drops out of reach for good, leaving them out of date.
      case lost

      /// Reports its sessions, drops out of reach, misses one attempt to reach it and is then back.
      case returning
    }

    enum Sessions: String {
      case several
      case none
    }

    enum Call: String {
      /// The agent and the person talk, and no instruction comes of it.
      case conversing

      /// The agent drafts an instruction anyone may send with a tap.
      case drafting

      /// The agent drafts an instruction that affects production.
      case draftingRisky

      /// The agent drafts an instruction too long to show in full on the card.
      case draftingLong

      /// The agent drafts a second instruction while the first is being sent, then drops it.
      case redrafting

      /// The Mac takes several seconds to confirm that it sent the instruction.
      case confirmingSlowly

      /// The connection drops as the person first taps Send, and is back moments later.
      case dropping

      /// The call never gets past connecting.
      case connecting

      /// The Mac turns the call down because the voice service is unavailable.
      case failing
    }

    enum Authentication: String {
      case succeeds

      /// The person isn't recognized the first time, and is from then on.
      case failsOnce
    }
  }
}

extension LaunchOptions.Script {
  init(environment: [String: String]) {
    mac = environment["PHONEIO_MAC"].flatMap(Mac.init) ?? .unpaired
    sessions = environment["PHONEIO_SESSIONS"].flatMap(Sessions.init) ?? .several
    call = environment["PHONEIO_CALL"].flatMap(Call.init) ?? .drafting
    authentication =
      environment["PHONEIO_AUTHENTICATION"].flatMap(Authentication.init) ?? .succeeds
    isMicrophoneDenied = environment["PHONEIO_MICROPHONE"] == "denied"
    areNotificationsDenied = environment["PHONEIO_NOTIFICATIONS"] == "denied"
    asksAboutCrashReports = environment["PHONEIO_ASKS_CRASH_REPORTS"] == "1"
  }
}
