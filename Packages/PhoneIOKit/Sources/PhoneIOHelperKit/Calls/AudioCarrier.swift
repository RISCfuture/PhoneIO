import AVFAudio
import Foundation
import PhoneIOCore

/// Carries a call's audio between a handset on the phone link and the voice session.
actor AudioCarrier {
  private let call: CallID
  private let session: any CarriedVoiceSession
  private let link: PhoneLink
  private let handset: Handset
  private let encoder: CallAudioEncoder
  private let decoder: CallAudioDecoder
  private var speaking: Task<Void, Never>?

  /// - Returns: `nil` when this Mac can't encode or decode the link's audio.
  init?(call: CallID, session: any CarriedVoiceSession, link: PhoneLink, handset: Handset) {
    guard
      let encoder = CallAudioEncoder(from: CallAudio.linear),
      let decoder = CallAudioDecoder(to: CallAudio.linear)
    else { return nil }
    self.call = call
    self.session = session
    self.link = link
    self.handset = handset
    self.encoder = encoder
    self.decoder = decoder
  }

  /// Sends the handset what the voice says, until ``stop()`` or the session's end.
  func start() {
    speaking = Task {
      for await samples in session.speech {
        await say(samples)
      }
    }
  }

  /// Passes what the handset's microphone heard to the voice session.
  func hear(_ packets: [Data]) async {
    let samples = packets.reduce(into: Data()) { samples, packet in
      decoder.buffer(from: packet).map { samples.append($0.linearSamples) }
    }
    if !samples.isEmpty { await session.hear(samples) }
  }

  func stop() {
    speaking?.cancel()
  }

  private func say(_ samples: Data) async {
    guard let buffer = AVAudioPCMBuffer(linearSamples: samples) else { return }
    let packets = encoder.packets(from: buffer)
    if !packets.isEmpty { await link.send(.voiced(call, packets), to: handset) }
  }
}
