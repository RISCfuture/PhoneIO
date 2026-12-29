public import Foundation
public import PhoneIOCore

/// What happened in one call, kept for the person to review.
public struct CallRecord: Codable, Sendable, Equatable, Identifiable {
  public let id: CallID
  public let startedAt: Date

  /// What each side said, in order.
  public private(set) var transcript: [Line] = []

  /// The session the call is about; `nil` for a call about nothing in particular.
  public internal(set) var subject: SessionKey?

  /// The instruction most recently drafted in the call.
  public internal(set) var draft: InstructionDraft?

  /// What became of the instruction; `nil` when none was sent.
  public internal(set) var delivery: Delivery?

  /// How the call ended; `nil` while it is ringing or under way.
  public internal(set) var outcome: Outcome?

  /// What the call has used of the paid services so far.
  public internal(set) var usage = Usage()

  init(id: CallID, startedAt: Date) {
    self.id = id
    self.startedAt = startedAt
  }

  /// Adds a fragment of speech, joining it to the speaker's line when they were already speaking.
  mutating func append(_ fragment: String, from speaker: Speaker) {
    if let last = transcript.indices.last, transcript[last].speaker == speaker {
      transcript[last].text += fragment
    } else {
      transcript.append(Line(speaker: speaker, text: fragment))
    }
  }

  public enum Speaker: String, Codable, Sendable {
    case person
    case agent
  }

  public struct Line: Codable, Sendable, Equatable {
    public let speaker: Speaker
    public internal(set) var text: String
  }

  public struct Usage: Codable, Sendable, Equatable {
    /// The seconds of voice the service billed.
    public internal(set) var voiceSeconds = 0

    /// The tokens the model behind the voice used.
    public internal(set) var backend = BackendUsage()

    /// Takes in what a voice event says of the session's use so far.
    mutating func count(_ event: VoiceEvent) {
      switch event {
        case .billed(let seconds), .closed(_, .some(let seconds)):
          voiceSeconds = max(voiceSeconds, seconds)
        case .thought(let tokens):
          backend += tokens
        default:
          break
      }
    }
  }

  public enum Outcome: Codable, Sendable, Equatable {
    /// The phone ended it.
    case ended(CallEnding)

    /// The helper ended it.
    case cancelled(CallCancellation)

    /// The call could not be placed or connected.
    case failed(String)
  }
}
