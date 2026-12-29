import AVFAudio
import LocalAuthentication
import PhoneIOCore

/// What the app relies on outside itself, so that tests and previews can stand in for it.
struct AppServices {
  /// The services a launch uses: stand-ins when a UI test scripts them, otherwise the real ones.
  static var current: Self {
    LaunchOptions().script.map(scripted) ?? live
  }

  private static var live: Self {
    Self(
      pairings: KeychainPairingStore(),
      openSocket: { RacingSocket(to: $0) },
      makeVoice: { VoiceConnection() },
      requestGrant: { try await RelayEnrollment.post($1, to: $0) },
      authenticate: {
        await authenticate(
          reason: String(localized: "Send this instruction to the coding session.")
        )
      },
      authenticationMethod: { .current },
      requestMicrophone: { await AVAudioApplication.requestRecordPermission() },
      isMicrophoneDenied: { AVAudioApplication.shared.recordPermission == .denied },
      showsNotifications: true,
      unsentInstructionsFile: UnsentInstructionStore.standardFile,
      areNotificationsDenied: { await AlertRegistration.isDenied() },
      needsCrashReportConsent: { CrashReporting.needsConsent }
    )
  }

  let pairings: any PairingStore
  let openSocket: (PairingInvitation) -> any LinkSocket
  let makeVoice: () -> any CallVoice

  /// Exchanges the phone’s push tokens for a relay’s grant.
  let requestGrant: (URL, RelayRegistration) async throws -> RelayGrant

  /// Checks that it is the phone’s owner who is sending an instruction.
  let authenticate: () async -> Bool

  /// How the phone checks that.
  let authenticationMethod: () -> AuthenticationMethod

  /// Asks for the microphone, unless the person has already answered.
  let requestMicrophone: () async -> Bool
  let isMicrophoneDenied: () -> Bool

  /// Whether to ask for and register for notifications.
  let showsNotifications: Bool

  /// Where the instructions no session has yet taken are kept; `nil` keeps them only in memory.
  let unsentInstructionsFile: URL?

  let areNotificationsDenied: () async -> Bool

  let needsCrashReportConsent: () -> Bool

  private static func authenticate(reason: String) async -> Bool {
    (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason))
      ?? false
  }
}
