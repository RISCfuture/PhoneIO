/// A voice that captions a made-up conversation and makes no sound.
final class ScriptedVoice: CallVoice {
  private static let wordInterval: Duration = .milliseconds(40)

  var onCaption: (Caption.Speaker, String) -> Void = { _, _ in }
  var onDisconnect: (_ wasLost: Bool) -> Void = { _ in }
  var onFalter: (_ isFaltering: Bool) -> Void = { _ in }
  var onSpeakerChange: (_ isOnSpeaker: Bool) -> Void = { _ in }
  var isMuted = false

  let offersSpeaker = true

  private let conversation: [(speaker: Caption.Speaker, text: String)]
  private var speaking: Task<Void, Never>?

  init(_ conversation: [(speaker: Caption.Speaker, text: String)] = SampleData.conversation) {
    self.conversation = conversation
  }

  func setSpeaker(on isOn: Bool) {
    onSpeakerChange(isOn)
  }

  func prepareAudioSession() {}
  func setOwnAudioSession(active _: Bool) {}
  func makeOffer() -> String { "" }

  func accept(answer _: String) {
    speaking = Task {
      for line in conversation { await caption(line.text, from: line.speaker) }
    }
  }

  func close() {
    speaking?.cancel()
  }

  private func caption(_ text: String, from speaker: Caption.Speaker) async {
    for word in text.split(separator: " ") {
      guard (try? await Task.sleep(for: Self.wordInterval)) != nil else { return }
      onCaption(speaker, "\(word) ")
    }
  }
}
