public import Foundation
public import PhoneIOCore

/// The helper's configuration that is not secret, kept in `~/.phoneio/settings.json`.
public struct HelperSettings: Codable, Sendable, Equatable {
  private static let defaultPhoneLinkPort = 47_211

  /// The loopback port the phone link listens on.
  public var phoneLinkPort: Int

  /// How to reach Apple's push service; absent until a push key is imported.
  public var push: PushConfiguration?

  /// The relay to ring through in place of the standard one.
  public var relayAddress: URL?

  /// The paired phone; absent until one connects.
  public var phone: PhoneRegistration?

  /// The paired phone's watch; absent until its app registers.
  public var watch: PhoneRegistration?

  public var voice: VoiceConfiguration

  /// The folders whose sessions and files a call may draw on; nothing from other folders leaves the Mac.
  public var projects: [String]

  /// Whether a spoken yes sends an instruction while the phone is locked.
  public var allowsSpokenYesWhileLocked: Bool

  /// When a waiting session is worth a phone call.
  public var away: AwayPolicy

  public var spending: SpendingPolicy

  /// The relay the helper rings through; `nil` while an imported push key rings the phone.
  public var relay: URL? {
    push == nil ? relayAddress ?? Relay.standard : nil
  }

  /// The relay that carries the phone link when the phone can't reach this Mac directly.
  public var linkRelay: URL { relayAddress ?? Relay.standard }

  /// Whether the helper has what it takes to ring the paired phone: a relay's grant when ringing
  /// through one, and the phone's push token otherwise.
  public var canRingPhone: Bool { canRing(.phone) }

  public init() {
    phoneLinkPort = Self.defaultPhoneLinkPort
    voice = .init()
    projects = []
    allowsSpokenYesWhileLocked = false
    away = .init()
    spending = .init()
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    phoneLinkPort =
      try container.decodeIfPresent(Int.self, forKey: .phoneLinkPort) ?? Self.defaultPhoneLinkPort
    push = try container.decodeIfPresent(PushConfiguration.self, forKey: .push)
    relayAddress = try container.decodeIfPresent(URL.self, forKey: .relayAddress)
    phone = try container.decodeIfPresent(PhoneRegistration.self, forKey: .phone)
    watch = try container.decodeIfPresent(PhoneRegistration.self, forKey: .watch)
    voice = try container.decodeIfPresent(VoiceConfiguration.self, forKey: .voice) ?? .init()
    projects = try container.decodeIfPresent([String].self, forKey: .projects) ?? []
    allowsSpokenYesWhileLocked =
      try container.decodeIfPresent(Bool.self, forKey: .allowsSpokenYesWhileLocked) ?? false
    away = try container.decodeIfPresent(AwayPolicy.self, forKey: .away) ?? .init()
    spending = try container.decodeIfPresent(SpendingPolicy.self, forKey: .spending) ?? .init()
  }

  /// Whether a folder is, or lies inside, a project the person opted in.
  public func allows(folder: String) -> Bool {
    projects.contains { folder.isFolder(within: $0) }
  }

  /// Opts a folder in to calls, or back out.
  public mutating func setProject(_ folder: String, isShared: Bool) {
    let folder = folder.resolvedFolder
    projects.removeAll { $0.resolvedFolder == folder }
    if isShared { projects.append(folder) }
  }
}

/// Identifies the push key and the app it may ring.
public struct PushConfiguration: Codable, Sendable, Equatable {
  /// The 10-character identifier of the APNs key.
  public var keyIdentifier: String

  public var teamIdentifier: String

  /// The phone app's bundle identifier.
  public var appIdentifier: String

  /// Whether the phone app is signed for distribution, which uses Apple's production service.
  public var isProduction: Bool

  public init(
    keyIdentifier: String,
    teamIdentifier: String,
    appIdentifier: String,
    isProduction: Bool
  ) {
    self.keyIdentifier = keyIdentifier
    self.teamIdentifier = teamIdentifier
    self.appIdentifier = appIdentifier
    self.isProduction = isProduction
  }
}

/// Which models speak and think during a call.
public struct VoiceConfiguration: Codable, Sendable, Equatable {
  /// The speech-to-speech model.
  public var liveModel = "gpt-live-1.2"

  /// The model the voice delegates lookups and drafting to.
  public var backendModel = "gpt-6-sol"

  public var voice = "marin"

  /// The model that judges whether a finished turn needs the person.
  public var classifierModel = "gpt-6-luna"

  public init() {}

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    func name(_ key: CodingKeys, default fallback: String) throws -> String {
      try container.decodeIfPresent(String.self, forKey: key) ?? fallback
    }
    liveModel = try name(.liveModel, default: liveModel)
    backendModel = try name(.backendModel, default: backendModel)
    voice = try name(.voice, default: voice)
    classifierModel = try name(.classifierModel, default: classifierModel)
  }
}

extension HelperSettings {
  /// Whether the helper has what it takes to ring a handset: a relay's grant when ringing through
  /// one, and the handset's push token otherwise.
  public func canRing(_ handset: Handset) -> Bool {
    guard let registration = self[handset], registration.takesCalls else { return false }
    return relay == nil ? registration.pushToken != nil : registration.relayGrant != nil
  }

  /// What the helper knows of a handset.
  public subscript(handset: Handset) -> PhoneRegistration? {
    get {
      switch handset {
        case .phone: phone
        case .watch: watch
      }
    }
    set {
      switch handset {
        case .phone: phone = newValue
        case .watch: watch = newValue
      }
    }
  }
}

extension HelperSettings {
  /// Takes up a handset's registration, keeping its push tokens only to ring with a push key.
  mutating func register(_ registration: PhoneRegistration, as handset: Handset = .phone) {
    let completed = registration.completed(by: self[handset])
    self[handset] = relay == nil ? completed : completed.withholdingTokens
  }

  /// Forgets the paired phone and its watch.
  mutating func forgetHandsets() {
    (phone, watch) = (nil, nil)
  }

  /// Rings through a relay in place of a push key, dropping the phone's tokens and a grant that
  /// some other relay issued.
  mutating func ring(through choice: RelayChoice) {
    let relayInUse = relay
    push = nil
    relayAddress = choice.address
    for handset in Handset.allCases {
      self[handset] = self[handset]?.withholdingTokens
      if relay != relayInUse { self[handset] = self[handset]?.with(grant: nil) }
    }
  }
}
