import AVFAudio
import Foundation
import WebRTC

/// The call's audio and event channel to the voice service, over WebRTC.
final class VoiceConnection: NSObject, CallVoice {
  private static let eventChannel = "oai-events"
  private static let gatheringLimit: Duration = .seconds(5)

  private static let factory: RTCPeerConnectionFactory = {
    RTCInitializeSSL()
    return RTCPeerConnectionFactory()
  }()

  private static var isOnSpeaker: Bool {
    AVAudioSession.sharedInstance().currentRoute.outputs
      .contains { $0.portType == .builtInSpeaker }
  }

  var onCaption: (Caption.Speaker, String) -> Void = { _, _ in }

  var onDisconnect: (_ wasLost: Bool) -> Void = { _ in }
  var onFalter: (_ isFaltering: Bool) -> Void = { _ in }
  var onSpeakerChange: (_ isOnSpeaker: Bool) -> Void = { _ in }

  var isMuted = false {
    didSet { microphone.isEnabled = !isMuted }
  }

  /// The Simulator plays through the Mac, which has no receiver to switch to.
  var offersSpeaker: Bool {
    #if targetEnvironment(simulator)
      false
    #else
      true
    #endif
  }

  private let peer: RTCPeerConnection
  private let microphone: RTCAudioTrack
  private let events: RTCDataChannel
  private var gathering: CheckedContinuation<Void, Never>?
  private var routeObserver: (any NSObjectProtocol)?

  override init() {
    let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
    let configuration = RTCConfiguration()
    configuration.sdpSemantics = .unifiedPlan
    guard
      let peer = Self.factory.peerConnection(
        with: configuration,
        constraints: constraints,
        delegate: nil
      ),
      let events = peer.dataChannel(
        forLabel: Self.eventChannel,
        configuration: RTCDataChannelConfiguration()
      )
    else { preconditionFailure("WebRTC refused its default configuration") }
    self.peer = peer
    self.events = events
    microphone = Self.factory.audioTrack(
      with: Self.factory.audioSource(with: constraints),
      trackId: "microphone"
    )
    super.init()
    peer.delegate = self
    events.delegate = self
    peer.add(microphone, streamIds: ["call"])
    followAudioRoute()
  }

  /// Leaves the audio session to the system's call interface, which starts and stops it.
  static func deferAudioToCallInterface() {
    let session = RTCAudioSession.sharedInstance()
    session.useManualAudio = true
    session.isAudioEnabled = false
  }

  /// Starts or stops the microphone and speaker as the system grants or withdraws the audio session.
  static func setAudio(active isActive: Bool) {
    let session = RTCAudioSession.sharedInstance()
    if isActive {
      session.audioSessionDidActivate(.sharedInstance())
    } else {
      session.audioSessionDidDeactivate(.sharedInstance())
    }
    session.isAudioEnabled = isActive
  }

  func setOwnAudioSession(active isActive: Bool) {
    let session = RTCAudioSession.sharedInstance()
    session.lockForConfiguration()
    try? session.setActive(isActive)
    session.unlockForConfiguration()
    Self.setAudio(active: isActive)
  }

  /// Also lets haptics play while the microphone is on, which the system otherwise silences.
  func prepareAudioSession() {
    let session = RTCAudioSession.sharedInstance()
    session.lockForConfiguration()
    defer { session.unlockForConfiguration() }
    try? session.setConfiguration(.webRTC())
    try? session.session.setAllowHapticsAndSystemSoundsDuringRecording(true)
  }

  func setSpeaker(on isOn: Bool) {
    let session = RTCAudioSession.sharedInstance()
    session.lockForConfiguration()
    defer { session.unlockForConfiguration() }
    try? session.overrideOutputAudioPort(isOn ? .speaker : .none)
  }

  /// Creates an offer complete with this phone's network candidates.
  func makeOffer() async throws -> String {
    let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
    let offer = try await peer.offer(for: constraints)
    try await peer.setLocalDescription(offer)
    await gatherCandidates()
    return peer.localDescription?.sdp ?? offer.sdp
  }

  func accept(answer: String) async throws {
    try await peer.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: answer))
  }

  func close() {
    routeObserver.map(NotificationCenter.default.removeObserver)
    events.close()
    peer.close()
  }

  private func followAudioRoute() {
    routeObserver = NotificationCenter.default.addObserver(
      forName: AVAudioSession.routeChangeNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.onSpeakerChange(Self.isOnSpeaker) }
    }
  }

  private func gatherCandidates() async {
    guard peer.iceGatheringState != .complete else { return }
    let timeout = Task {
      try? await Task.sleep(for: Self.gatheringLimit)
      finishGathering()
    }
    await withCheckedContinuation { gathering = $0 }
    timeout.cancel()
  }

  private func finishGathering() {
    gathering?.resume()
    gathering = nil
  }

  private func receive(_ event: VoiceEvent) {
    switch event.type {
      case "session.output_transcript.delta": event.delta.map { onCaption(.agent, $0) }
      case "session.input_transcript.delta": event.delta.map { onCaption(.person, $0) }
      case "session.closed": onDisconnect(false)
      default: break
    }
  }

  /// An event from the voice service, reduced to the fields the phone reads.
  nonisolated private struct VoiceEvent: Decodable, Sendable {
    let type: String
    let delta: String?
  }
}

extension VoiceConnection: RTCPeerConnectionDelegate {
  nonisolated func peerConnection(_: RTCPeerConnection, didChange state: RTCIceGatheringState) {
    guard state == .complete else { return }
    Task { @MainActor in finishGathering() }
  }

  nonisolated func peerConnection(_: RTCPeerConnection, didChange state: RTCIceConnectionState) {
    Task { @MainActor in
      switch state {
        case .failed, .closed: onDisconnect(true)
        case .disconnected: onFalter(true)
        case .connected, .completed: onFalter(false)
        default: break
      }
    }
  }

  nonisolated func peerConnection(_: RTCPeerConnection, didChange _: RTCSignalingState) {}
  nonisolated func peerConnection(_: RTCPeerConnection, didAdd _: RTCMediaStream) {}
  nonisolated func peerConnection(_: RTCPeerConnection, didRemove _: RTCMediaStream) {}
  nonisolated func peerConnectionShouldNegotiate(_: RTCPeerConnection) {}
  nonisolated func peerConnection(_: RTCPeerConnection, didGenerate _: RTCIceCandidate) {}
  nonisolated func peerConnection(_: RTCPeerConnection, didRemove _: [RTCIceCandidate]) {}
  nonisolated func peerConnection(_: RTCPeerConnection, didOpen _: RTCDataChannel) {}
}

extension VoiceConnection: RTCDataChannelDelegate {
  nonisolated func dataChannelDidChangeState(_: RTCDataChannel) {}

  nonisolated func dataChannel(_: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
    guard let event = try? JSONDecoder().decode(VoiceEvent.self, from: buffer.data) else { return }
    Task { @MainActor in receive(event) }
  }
}
