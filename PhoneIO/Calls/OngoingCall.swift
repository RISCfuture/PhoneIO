import Foundation
import PhoneIOCore

/// The call the phone is ringing for or carrying.
struct OngoingCall: Identifiable {
  let id: CallID
  private(set) var phase: Phase

  /// The session the call is about now, when the phone knows it.
  private(set) var subject: SessionKey?

  var isMuted = false
  var isOnSpeaker = false

  /// Whether the call can be moved between the speaker and the receiver.
  var offersSpeaker = false

  /// Whether the system's call interface shows the call; otherwise only the app does.
  var isHostedBySystem = true

  /// Why the call is quiet, when the helper has said so.
  var lull: CallLull?

  /// Whether the audio has dropped out and is trying to come back.
  var isReconnecting = false

  /// The latest instruction drafted and how far sending it has come.
  var delivery: InstructionDelivery?

  /// The session the draft is for, which the call may since have moved on from.
  private(set) var draftSubject: SessionKey?

  /// What each side has said, in order.
  private(set) var captions: [Caption] = []

  /// When the two sides could first hear each other.
  private(set) var connectedAt: Date?

  /// The latest instruction drafted, awaiting the person's go-ahead or already sent.
  var draft: InstructionDraft? { delivery?.draft }

  /// Whether the drafted instruction has gone to the session.
  var isDraftSent: Bool { delivery?.state == .sent }

  /// Why neither side is speaking, when there is a reason the person should know.
  var silence: CallSilence? {
    guard phase == .talking else { return nil }
    if isReconnecting { return .reconnecting }
    return switch lull {
      case .working: .working
      case .holding: .holding
      case nil: nil
    }
  }

  init(id: CallID, phase: Phase, subject: SessionKey? = nil) {
    self.id = id
    self.phase = phase
    self.subject = subject
  }

  /// Moves on from ringing once the person answers.
  mutating func answer() {
    phase = .connecting
  }

  mutating func connect(at date: Date = .now) {
    phase = .talking
    connectedAt = date
  }

  mutating func discuss(_ session: SessionKey) {
    subject = session
  }

  /// Takes a new draft for the session under discussion.
  mutating func take(_ draft: InstructionDraft) {
    delivery = InstructionDelivery(of: draft)
    draftSubject = subject
  }

  /// Marks the draft as sent, unless a newer one has taken its place.
  ///
  /// - Parameter id: The draft that was sent; `nil` means the latest one.
  mutating func confirmSent(_ id: InstructionDraft.ID?) {
    if id == nil || id == draft?.id { delivery?.confirm() }
  }

  /// Notes that the helper did not send the draft, unless a newer one has taken its place.
  mutating func refuse(_ id: InstructionDraft.ID) {
    if id == draft?.id { delivery?.refuse() }
  }

  /// Drops a draft that can no longer be sent.
  mutating func withdraw(_ id: InstructionDraft.ID) {
    if id == draft?.id { delivery = nil }
  }

  /// Adds a fragment of speech, joining it to the speaker's caption when they were already speaking.
  mutating func append(_ fragment: String, from speaker: Caption.Speaker) {
    if let last = captions.indices.last, captions[last].speaker == speaker {
      captions[last].text += fragment
    } else {
      captions.append(Caption(id: captions.count, speaker: speaker, text: fragment))
    }
  }

  enum Phase {
    case ringing
    case connecting
    case talking
  }
}

/// Why a call that is under way has gone quiet.
enum CallSilence {
  /// The agent is looking something up or checking with the Mac.
  case working

  /// The line is held open in case the coding agent comes straight back.
  case holding

  /// The audio dropped out and is trying to come back.
  case reconnecting
}

/// A stretch of speech by one side of the call.
struct Caption: Identifiable, Equatable {
  let id: Int
  let speaker: Speaker
  var text: String

  enum Speaker {
    case person
    case agent
  }
}
