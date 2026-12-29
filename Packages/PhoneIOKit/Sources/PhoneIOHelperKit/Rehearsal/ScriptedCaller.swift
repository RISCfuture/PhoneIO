import Foundation

/// Plays the person's side of a call from a script, so the voice agent can be tried without a
/// phone: it speaks each line once the agent has had its say and gone quiet.
actor ScriptedCaller {
  private let lines: [String]
  private let speech: any SpeechSynthesizing
  private let pacing: Pacing
  private let clock = ContinuousClock()

  private var lastActivity: ContinuousClock.Instant
  private var hasAgentSpoken = false
  private var isAgentWorking = false

  private var hasAgentYielded: Bool {
    hasAgentSpoken && !isAgentWorking && clock.now - lastActivity >= pacing.patience
  }

  init(lines: [String], speech: any SpeechSynthesizing, pacing: Pacing = .init()) {
    self.lines = lines
    self.speech = speech
    self.pacing = pacing
    lastActivity = clock.now
  }

  /// Notes that the agent is speaking.
  func agentSpoke() {
    hasAgentSpoken = true
    lastActivity = clock.now
  }

  /// Notes that the agent began, or finished, a piece of work behind the voice. What came of it
  /// is still to be said, so the caller waits to hear from the agent again.
  func agentIsWorking(_ isWorking: Bool) {
    isAgentWorking = isWorking
    hasAgentSpoken = false
    lastActivity = clock.now
  }

  /// Speaks the lines in turn, then hears the agent out.
  ///
  /// Silence is sent between lines, as a phone's microphone would send it.
  func converse(over session: any RehearsedVoiceSession) async {
    let recordings = await recordings()
    for recording in recordings {
      await keepQuiet(over: session)
      await say(recording, over: session)
    }
    await keepQuiet(over: session)
  }

  private func recordings() async -> [Data] {
    var recordings: [Data] = []
    for line in lines {
      if let recording = try? await speech.audio(for: line) { recordings.append(recording) }
    }
    return recordings
  }

  /// Sends silence until the agent has spoken and then stayed quiet, or has said nothing for too long.
  private func keepQuiet(over session: any RehearsedVoiceSession) async {
    let silence = Data(count: pacing.bytesPerChunk)
    let start = clock.now
    while !Task.isCancelled, !hasAgentYielded, clock.now - start < pacing.longestWait {
      await session.hear(silence)
      try? await clock.sleep(for: pacing.chunk)
    }
  }

  private func say(_ recording: Data, over session: any RehearsedVoiceSession) async {
    var rest = recording[...]
    while !Task.isCancelled, !rest.isEmpty {
      await session.hear(Data(rest.prefix(pacing.bytesPerChunk)))
      rest = rest.dropFirst(pacing.bytesPerChunk)
      try? await clock.sleep(for: pacing.chunk)
    }
    hasAgentSpoken = false
    lastActivity = clock.now
  }

  struct Pacing: Sendable {
    /// How much audio goes out at a time, and how often.
    var chunk: Duration = .milliseconds(100)

    /// The bytes in one chunk of mono 16-bit PCM at 24 kHz.
    var bytesPerChunk = 4_800

    /// How long the agent must stay quiet before the caller takes it to have finished.
    var patience: Duration = .seconds(3)

    /// How long the caller waits for the agent before speaking regardless.
    var longestWait: Duration = .seconds(45)
  }
}
