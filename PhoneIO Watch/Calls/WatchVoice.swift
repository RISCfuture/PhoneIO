import AVFAudio
import PhoneIOCore

/// The call's microphone and speaker, in the packets the phone link carries.
nonisolated final class WatchVoice {
  /// The shortest stretch the microphone hands over at a time, in seconds.
  private static let tapLength = 0.1

  private static let capturedBacklog = 16

  /// What the microphone hears while the call isn't muted, a stretch of packets at a time.
  let heard: AsyncStream<[Data]>

  var isMuted: Bool {
    get { engine.inputNode.isVoiceProcessingInputMuted }
    set { engine.inputNode.isVoiceProcessingInputMuted = newValue }
  }

  private let engine = AVAudioEngine()
  private let player = AVAudioPlayerNode()
  private let decoder: CallAudioDecoder
  private let hearing: AsyncStream<[Data]>.Continuation
  private var capturing: AsyncStream<AVReadOnlyAudioPCMBuffer>.Continuation?

  /// - Throws: ``WatchVoiceError/noCodec`` when the watch can't decode the link's audio.
  init() throws(WatchVoiceError) {
    guard let decoder = CallAudioDecoder(to: CallAudio.playable) else { throw .noCodec }
    self.decoder = decoder
    (heard, hearing) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(64))
  }

  /// Sets the audio session up for a two-way voice call, without starting it; the system's call
  /// interface starts and stops it.
  static func prepareAudioSession() throws {
    try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .voiceChat)
  }

  /// Starts the microphone and the speaker, once the system has started the audio session.
  func start() throws {
    let microphone = engine.inputNode
    try microphone.setVoiceProcessingEnabled(true)
    engine.attach(player)
    try engine.connectNode(player, to: engine.mainMixerNode, format: CallAudio.playable)
    let format = microphone.outputFormat(forBus: 0)
    guard CallAudioEncoder(from: format) != nil else { throw WatchVoiceError.noCodec }
    let (captured, capturing) = AsyncStream.makeStream(
      of: AVReadOnlyAudioPCMBuffer.self,
      bufferingPolicy: .bufferingNewest(Self.capturedBacklog)
    )
    self.capturing = capturing
    let frames = AVAudioFrameCount(format.sampleRate * Self.tapLength)
    try microphone.installAudioTap(onBus: 0, bufferSize: frames, format: format) { buffer, _ in
      capturing.yield(buffer)
    }
    Task.detached { [hearing] in
      guard let encoder = CallAudioEncoder(from: format) else { return }
      for await buffer in captured {
        let packets = encoder.packets(from: AVAudioPCMBuffer(copying: buffer))
        if !packets.isEmpty { hearing.yield(packets) }
      }
    }
    try engine.start()
    try player.playAudio()
  }

  /// Plays what the voice said next.
  func play(_ packets: [Data]) {
    for packet in packets {
      decoder.buffer(from: packet).map { player.scheduleBuffer($0) }
    }
  }

  func stop() {
    capturing?.finish()
    hearing.finish()
    engine.inputNode.removeTap(onBus: 0)
    player.stop()
    engine.stop()
  }
}

/// Why the watch could not carry a call's audio.
enum WatchVoiceError: Error {
  /// The watch has no codec for the audio the phone link carries.
  case noCodec
}
