import AVFAudio
import CallKit
import Foundation
import PhoneIOCore

/// Shows calls in the system's call interface and reports what the person does there.
final class CallCenter: NSObject, CXProviderDelegate {
  /// Whether the system can show a call the person places from the app; the Simulator has no call interface.
  static var hostsOutgoingCalls: Bool {
    #if targetEnvironment(simulator)
      false
    #else
      true
    #endif
  }

  /// Called with what the person did; fulfill or fail the action once it is carried out.
  var onAction: (Action) -> Void = { _ in }

  /// Called when the system hands the app the audio session, and when it takes it back.
  var onAudio: (_ isActive: Bool) -> Void = { _ in }

  private let provider: CXProvider
  private let controller = CXCallController()

  override init() {
    let configuration = CXProviderConfiguration()
    configuration.supportsVideo = false
    configuration.maximumCallGroups = 1
    configuration.maximumCallsPerCallGroup = 1
    configuration.supportedHandleTypes = [.generic]
    provider = CXProvider(configuration: configuration)
    super.init()
    provider.setDelegate(self, queue: .main)
  }

  /// Rings for an incoming call.
  ///
  /// - Parameter completion: Called with whether the phone is ringing, and whether a Focus kept it from ringing.
  func reportIncoming(
    _ announcement: CallAnnouncement,
    completion: @escaping @MainActor (_ isRinging: Bool, _ wasFiltered: Bool) -> Void
  ) {
    let update = CXCallUpdate()
    update.remoteHandle = CXHandle(type: .generic, value: announcement.caller)
    update.localizedCallerName = announcement.caller
    update.hasVideo = false
    update.supportsHolding = false
    update.supportsGrouping = false
    update.supportsUngrouping = false
    update.supportsDTMF = false
    provider.reportNewIncomingCall(with: announcement.call, update: update) { error in
      let code = (error as? CXErrorCodeIncomingCallError)?.code
      let isRinging = error == nil
      let wasFiltered = code == .filteredByDoNotDisturb || code == .filteredByBlockList
      Task { @MainActor in completion(isRinging, wasFiltered) }
    }
  }

  /// Asks the system to start a call the person placed from the app.
  func startOutgoing(_ call: CallID, to name: String) async throws {
    let action = CXStartCallAction(call: call, handle: CXHandle(type: .generic, value: name))
    action.contactIdentifier = name
    try await controller.request(CXTransaction(action: action))
  }

  /// Asks the system to end a call, as though the person hung up.
  func hangUp(_ call: CallID) async {
    try? await controller.request(CXTransaction(action: CXEndCallAction(call: call)))
  }

  func setMuted(_ isMuted: Bool, in call: CallID) async {
    try? await controller.request(
      CXTransaction(action: CXSetMutedCallAction(call: call, muted: isMuted))
    )
  }

  func reportConnecting(_ call: CallID) {
    provider.reportOutgoingCall(with: call, startedConnectingAt: nil)
  }

  func reportConnected(_ call: CallID) {
    provider.reportOutgoingCall(with: call, connectedAt: nil)
  }

  /// Tells the system the call ended without the person ending it.
  func reportEnded(_ call: CallID, reason: CXCallEndedReason) {
    provider.reportCall(with: call, endedAt: nil, reason: reason)
  }

  // MARK: CXProviderDelegate

  func providerDidReset(_: CXProvider) {
    onAction(.reset)
  }

  func provider(_: CXProvider, perform action: CXStartCallAction) {
    onAction(.start(action))
  }

  func provider(_: CXProvider, perform action: CXAnswerCallAction) {
    onAction(.answer(action))
  }

  func provider(_: CXProvider, perform action: CXEndCallAction) {
    onAction(.end(action))
  }

  func provider(_: CXProvider, perform action: CXSetMutedCallAction) {
    onAction(.mute(action))
  }

  func provider(_: CXProvider, didActivate _: AVAudioSession) {
    onAudio(true)
  }

  func provider(_: CXProvider, didDeactivate _: AVAudioSession) {
    onAudio(false)
  }

  enum Action {
    case start(CXStartCallAction)
    case answer(CXAnswerCallAction)
    case end(CXEndCallAction)
    case mute(CXSetMutedCallAction)

    /// The system dropped every call.
    case reset
  }
}
