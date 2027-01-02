import Foundation
import PhoneIOCore
import PhoneIOHelperKit
import Synchronization

extension HelperServices {
  /// A helper whose phone never answers and whose person never leaves the Mac, for UI tests and
  /// previews.
  static func stubbed(for scenario: TestScenario) -> Self {
    .init(
      paths: scenario.paths,
      registry: SessionRegistry(sessions: scenario.sessions),
      settings: SettingsStore(paths: scenario.paths),
      secrets: InMemorySecretStore(scenario.secrets),
      push: SilentPushSender(),
      voice: MuteVoice(),
      presence: PersonAtTheMac(isMicrophoneInUse: scenario.isMicrophoneInUse),
      classifier: ClosingWordsClassifier()
    )
  }
}

/// Keeps secrets for as long as the app runs.
nonisolated final class InMemorySecretStore: SecretStore {
  private let secrets: Mutex<[Secret: String]>

  init(_ secrets: [Secret: String]) {
    self.secrets = Mutex(secrets)
  }

  func read(_ secret: Secret) -> String? {
    secrets.withLock { $0[secret] }
  }

  func write(_ value: String, for secret: Secret) {
    secrets.withLock { $0[secret] = value }
  }

  func remove(_ secret: Secret) {
    secrets.withLock { $0[secret] = nil }
  }
}

/// Accepts every push and sends none, so a call rings until it times out.
nonisolated private struct SilentPushSender: PushSending, PhoneNotifying {
  func ring(_: CallAnnouncement, phone _: PhoneRegistration, handset _: Handset) {}

  func notify(_: PhoneNotice, phone _: PhoneRegistration) {}
}

nonisolated private struct MuteVoice: VoiceService, VoiceCarrying {
  func startSession(offer _: String, briefing _: VoiceBriefing) throws -> any VoiceSession {
    throw VoiceError.noKey
  }

  func startCarriedSession(briefing _: VoiceBriefing) throws -> any CarriedVoiceSession {
    throw VoiceError.noKey
  }
}

nonisolated private struct PersonAtTheMac: PresenceSensing {
  let isMicrophoneInUse: Bool

  func presence() -> Presence {
    .init(
      isScreenLocked: false,
      isDisplayAsleep: false,
      idle: .zero,
      isMicrophoneInUse: isMicrophoneInUse
    )
  }
}

final class StubLoginItem: LoginItemRegistering {
  private(set) var status = LoginItemStatus.disabled

  func setEnabled(_ isEnabled: Bool) {
    status = isEnabled ? .enabled : .disabled
  }
}
