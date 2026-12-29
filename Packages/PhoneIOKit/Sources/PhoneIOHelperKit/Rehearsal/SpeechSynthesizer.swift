import Foundation

/// Turns a line of text into a caller's voice.
protocol SpeechSynthesizing: Sendable {
  /// The line spoken, as mono 16-bit PCM at 24 kHz.
  func audio(for line: String) async throws -> Data
}

/// Speaks with the Mac's own `say` command.
struct SaySpeech: SpeechSynthesizing {
  private static let say = URL(fileURLWithPath: "/usr/bin/say")
  private static let format = "LEI16@24000"

  func audio(for line: String) async throws -> Data {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let (script, recording) = (
      folder.appending(path: "line.txt"), folder.appending(path: "line.wav")
    )
    try Data(line.utf8).write(to: script)

    let output = try await ChildProcess.run(
      Self.say,
      arguments: ["-f", script.path, "-o", recording.path, "--data-format=\(Self.format)"]
    )
    guard output.status == 0 else { throw SpeechError.failed(output.text) }
    return try WaveFile.samples(in: Data(contentsOf: recording))
  }
}

/// Reads the audio out of a WAVE file.
enum WaveFile {
  private static let dataChunk = Data("data".utf8)
  private static let sizeLength = 4

  /// The samples the file carries, without its headers.
  static func samples(in file: Data) throws -> Data {
    guard let marker = file.range(of: dataChunk) else { throw SpeechError.failed("") }
    return file.suffix(from: min(marker.upperBound + sizeLength, file.endIndex))
  }
}

enum SpeechError: LocalizedError {
  case failed(String)

  var errorDescription: String? {
    String(localized: "Couldn’t speak the rehearsal’s lines.", bundle: .module)
  }

  var failureReason: String? {
    switch self {
      case .failed(let output): output.isEmpty ? nil : output
    }
  }
}
