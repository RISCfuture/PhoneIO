import AVFAudio
import Foundation

/// The quiet sounds that fill a call’s silences, so a pause doesn’t sound like a dead line.
final class CallTone {
  private static let fadeS = 0.15

  private var player: AVAudioPlayer?
  private var playing: CallSilence?

  /// Plays the sound for a silence until told otherwise; `nil` fades it out.
  func play(_ silence: CallSilence?) {
    guard silence != playing else { return }
    playing = silence
    fadeOut()
    guard let silence, let player = try? AVAudioPlayer(data: silence.loop, fileTypeHint: "wav")
    else { return }
    player.numberOfLoops = -1
    player.play()
    self.player = player
  }

  private func fadeOut() {
    guard let fading = player else { return }
    player = nil
    fading.setVolume(0, fadeDuration: Self.fadeS)
    Task {
      try? await Task.sleep(for: .seconds(Self.fadeS))
      fading.stop()
    }
  }
}

/// One soft note of a sound.
private struct Note {
  let startS: Double
  let pitchHz: Double
  let lengthS: Double
}

extension CallSilence {
  private static let sampleRateHz = 24_000.0
  private static let loudness = 0.22

  /// The notes of one round of the sound, and how long the round lasts.
  private var round: (notes: [Note], lengthS: Double) {
    switch self {
      case .working:
        (
          [
            Note(startS: 0, pitchHz: 659.3, lengthS: 0.16),
            Note(startS: 0.3, pitchHz: 523.3, lengthS: 0.2)
          ], 1.9
        )
      case .holding:
        ([Note(startS: 0, pitchHz: 440, lengthS: 0.3)], 3.2)
      case .reconnecting:
        ((0..<3).map { Note(startS: Double($0) * 0.2, pitchHz: 392, lengthS: 0.12) }, 1.8)
    }
  }

  /// One round of the sound as a WAV file, to play over and over.
  fileprivate var loop: Data {
    let (notes, lengthS) = round
    var samples = [Double](repeating: 0, count: Int(lengthS * Self.sampleRateHz))
    for note in notes {
      let first = Int(note.startS * Self.sampleRateHz)
      for offset in 0..<Int(note.lengthS * Self.sampleRateHz) where first + offset < samples.count {
        samples[first + offset] += Self.level(of: note, atS: Double(offset) / Self.sampleRateHz)
      }
    }
    return Self.wave(of: samples)
  }

  /// A note that comes in quickly and dies away, with an octave above it for warmth.
  private static func level(of note: Note, atS time: Double) -> Double {
    let attack = min(time / 0.01, 1)
    let release = min((note.lengthS - time) / 0.02, 1)
    let envelope = attack * release * exp(-time / (note.lengthS / 2.5))
    let phase = 2 * Double.pi * note.pitchHz * time
    return loudness * envelope * (sin(phase) + 0.18 * sin(2 * phase))
  }

  /// Mono 16-bit samples behind a WAV header.
  private static func wave(of samples: [Double]) -> Data {
    let bytes = UInt32(samples.count * 2)
    var data = Data("RIFF".utf8)
    data.append(littleEndian: 36 + bytes)
    data.append(Data("WAVEfmt ".utf8))
    data.append(littleEndian: UInt32(16))
    data.append(littleEndian: UInt16(1))
    data.append(littleEndian: UInt16(1))
    data.append(littleEndian: UInt32(sampleRateHz))
    data.append(littleEndian: UInt32(sampleRateHz) * 2)
    data.append(littleEndian: UInt16(2))
    data.append(littleEndian: UInt16(16))
    data.append(Data("data".utf8))
    data.append(littleEndian: bytes)
    for sample in samples {
      data.append(littleEndian: Int16(max(-1, min(1, sample)) * Double(Int16.max)))
    }
    return data
  }
}

extension Data {
  fileprivate mutating func append(littleEndian value: some FixedWidthInteger) {
    append(
      contentsOf: (0..<value.bitWidth / 8).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
    )
  }
}
