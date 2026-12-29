/// The audio and captions of one call.
protocol CallVoice: AnyObject {
  /// Called with each fragment of what either side says.
  var onCaption: (Caption.Speaker, String) -> Void { get set }

  /// Called when the conversation ends without the person hanging up, with whether the connection
  /// was lost rather than closed.
  var onDisconnect: (_ wasLost: Bool) -> Void { get set }

  /// Called when the audio drops out, and again when it comes back.
  var onFalter: (_ isFaltering: Bool) -> Void { get set }

  /// Called with whether the call plays through the speaker, each time that changes.
  var onSpeakerChange: (_ isOnSpeaker: Bool) -> Void { get set }

  var isMuted: Bool { get set }

  /// Whether the device can move the call between the speaker and the receiver.
  var offersSpeaker: Bool { get }

  /// Plays the call through the speaker, or else through the receiver or connected headphones.
  func setSpeaker(on isOn: Bool)

  /// Sets the audio session up for a two-way voice call, without starting it.
  func prepareAudioSession()

  /// Starts or stops the audio session itself, for a call the system’s call interface doesn’t host.
  func setOwnAudioSession(active isActive: Bool)

  /// Creates the offer to send to the voice service.
  func makeOffer() async throws -> String

  /// Completes the connection with the voice service’s answer.
  func accept(answer: String) async throws

  func close()
}
