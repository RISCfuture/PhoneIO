import Foundation
import PhoneIOCore

extension AppServices {
  /// Services that act out a script, without the network, the microphone, Face ID or any system
  /// prompt.
  static func scripted(_ script: LaunchOptions.Script) -> Self {
    let mac = ScriptedMac(script)
    var recognizesPerson = script.authentication == .succeeds
    return Self(
      pairings: InMemoryPairingStore(script.mac == .unpaired ? nil : SampleData.invitation),
      openSocket: { _ in mac.openSocket() },
      makeVoice: { ScriptedVoice(script.call.conversation) },
      requestGrant: { _, _ in throw URLError(.notConnectedToInternet) },
      authenticate: {
        defer { recognizesPerson = true }
        return recognizesPerson
      },
      authenticationMethod: { .faceID },
      requestMicrophone: { !script.isMicrophoneDenied },
      isMicrophoneDenied: { script.isMicrophoneDenied },
      showsNotifications: false,
      unsentInstructionsFile: nil,
      areNotificationsDenied: { script.areNotificationsDenied },
      needsCrashReportConsent: { script.asksAboutCrashReports }
    )
  }
}

extension LaunchOptions.Script.Call {
  /// What is said in the call.
  fileprivate var conversation: [(speaker: Caption.Speaker, text: String)] {
    switch self {
      case .conversing: SampleData.unfinishedConversation
      case .draftingRisky: SampleData.riskyConversation
      default: SampleData.conversation
    }
  }
}

/// Remembers a pairing only until the app quits.
final class InMemoryPairingStore: PairingStore {
  var invitation: PairingInvitation?

  init(_ invitation: PairingInvitation?) {
    self.invitation = invitation
  }
}
