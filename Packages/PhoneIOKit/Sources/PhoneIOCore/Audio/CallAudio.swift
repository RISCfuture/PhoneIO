public import AVFAudio
public import Foundation

/// The audio a call carries over the phone link: Opus, mono at 24 kHz, in packets of 20 ms.
public enum CallAudio {
  /// The samples in a second of a call’s audio.
  public static let sampleRate = 24_000.0

  /// Mono 16-bit PCM, as the voice service takes and gives it.
  public static let linear: AVAudioFormat = {
    guard
      let format = AVAudioFormat(
        commonFormat: .pcmFormatInt16,
        sampleRate: sampleRate,
        channels: 1,
        interleaved: true
      )
    else { preconditionFailure("Mono 16-bit PCM is always a valid format") }
    return format
  }()

  /// Mono floating-point PCM, as an audio engine plays it.
  public static let playable: AVAudioFormat = {
    guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
      preconditionFailure("Mono floating-point PCM is always a valid format")
    }
    return format
  }()

  static let framesPerPacket: AVAudioFrameCount = 480

  static let packets: AVAudioFormat = {
    var description = AudioStreamBasicDescription(
      mSampleRate: sampleRate,
      mFormatID: kAudioFormatOpus,
      mFormatFlags: 0,
      mBytesPerPacket: 0,
      mFramesPerPacket: framesPerPacket,
      mBytesPerFrame: 0,
      mChannelsPerFrame: 1,
      mBitsPerChannel: 0,
      mReserved: 0
    )
    guard let format = unsafe AVAudioFormat(streamDescription: &description) else {
      preconditionFailure("Opus at 24 kHz is always a valid format")
    }
    return format
  }()
}

/// Turns audio into the packets a call carries.
public final class CallAudioEncoder {
  private static let bitRate = 24_000
  private static let packetsPerBuffer: AVAudioPacketCount = 64

  private let converter: AVAudioConverter

  /// - Parameter source: The format of the audio to encode.
  /// - Returns: `nil` when the device can't encode from `source`.
  public init?(from source: AVAudioFormat) {
    guard let converter = AVAudioConverter(from: source, to: CallAudio.packets) else { return nil }
    converter.bitRate = Self.bitRate
    self.converter = converter
  }

  /// The packets that `buffer` completes. Audio that doesn't yet fill a packet waits for the next
  /// buffer.
  public func packets(from buffer: AVAudioPCMBuffer) -> [Data] {
    let compressed = AVAudioCompressedBuffer(
      format: CallAudio.packets,
      packetCapacity: Self.packetsPerBuffer,
      maximumPacketSize: converter.maximumOutputPacketSize
    )
    converter.convert(to: compressed, from: buffer)
    guard let descriptions = unsafe compressed.packetDescriptions else { return [] }
    return (0..<Int(compressed.packetCount)).map { index in
      let packet = unsafe descriptions[index]
      return unsafe Data(
        bytes: compressed.data + Int(packet.mStartOffset),
        count: Int(packet.mDataByteSize)
      )
    }
  }
}

/// Turns the packets a call carries back into audio.
public final class CallAudioDecoder {
  private let converter: AVAudioConverter
  private let output: AVAudioFormat

  /// - Parameter output: The format to decode to, at ``CallAudio/sampleRate``.
  /// - Returns: `nil` when the device can't decode to `output`.
  public init?(to output: AVAudioFormat) {
    guard let converter = AVAudioConverter(from: CallAudio.packets, to: output) else { return nil }
    self.converter = converter
    self.output = output
  }

  private static func compressed(_ packet: Data) -> AVAudioCompressedBuffer {
    let compressed = AVAudioCompressedBuffer(
      format: CallAudio.packets,
      packetCapacity: 1,
      maximumPacketSize: packet.count
    )
    unsafe packet.copyBytes(
      to: compressed.data.assumingMemoryBound(to: UInt8.self),
      count: packet.count
    )
    compressed.byteLength = UInt32(packet.count)
    compressed.packetCount = 1
    unsafe compressed.packetDescriptions?.pointee = AudioStreamPacketDescription(
      mStartOffset: 0,
      mVariableFramesInPacket: 0,
      mDataByteSize: UInt32(packet.count)
    )
    return compressed
  }

  /// The audio in one packet, or `nil` when the packet yields none.
  public func buffer(from packet: Data) -> AVAudioPCMBuffer? {
    guard
      !packet.isEmpty,
      let decoded = AVAudioPCMBuffer(
        pcmFormat: output,
        frameCapacity: CallAudio.framesPerPacket * 2
      )
    else { return nil }
    converter.convert(to: decoded, from: Self.compressed(packet))
    return decoded.frameLength > 0 ? decoded : nil
  }
}

extension AVAudioConverter {
  /// Converts one buffer, leaving the converter ready for the next.
  fileprivate func convert(to output: AVAudioBuffer, from input: AVAudioBuffer) {
    var isConsumed = false
    unsafe convert(to: output, error: nil) { _, status in
      guard !isConsumed else {
        unsafe status.pointee = .noDataNow
        return nil
      }
      isConsumed = true
      unsafe status.pointee = .haveData
      return input
    }
  }
}

extension AVAudioPCMBuffer {
  /// The buffer's audio as the bytes of mono 16-bit PCM; empty for a buffer in another format.
  public var linearSamples: Data {
    guard let channels = unsafe int16ChannelData else { return Data() }
    return unsafe Data(bytes: channels[0], count: Int(frameLength) * MemoryLayout<Int16>.size)
  }

  /// A buffer of mono 16-bit PCM at ``CallAudio/sampleRate``.
  ///
  /// - Returns: `nil` when `samples` holds no whole sample.
  public convenience init?(linearSamples samples: Data) {
    let frames = AVAudioFrameCount(samples.count / MemoryLayout<Int16>.size)
    guard frames > 0 else { return nil }
    self.init(pcmFormat: CallAudio.linear, frameCapacity: frames)
    guard let channels = unsafe int16ChannelData else { return nil }
    frameLength = frames
    unsafe samples.copyBytes(
      to: UnsafeMutableRawBufferPointer(
        start: channels[0],
        count: Int(frames) * MemoryLayout<Int16>.size
      )
    )
  }
}
