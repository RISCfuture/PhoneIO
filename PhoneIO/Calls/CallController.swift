import CallKit
import Foundation
import Observation
import PhoneIOCore
import UIKit

/// Carries a call from the push or tap that starts it to its end.
@Observable
final class CallController {
  private static let agentName = "PhoneIO"
  private static let ringLimit: Duration = .seconds(55)
  private static let connectLimit: Duration = .seconds(20)

  /// How soon the helper confirms that it sent an instruction when nothing holds it up.
  private static let usualConfirmation: Duration = .seconds(2)

  /// How much longer to wait for that, which is more than the half minute the helper gives a session
  /// to take the instruction.
  private static let confirmationLimit: Duration = .seconds(40)

  /// How long neither side speaks before a sound marks the silence.
  private static let quietBeforeTone: Duration = .milliseconds(1_200)

  private(set) var call: OngoingCall?

  /// Why the last call ended without the person’s doing, until they dismiss the explanation.
  var failure: CallFailure?

  /// The call for the app to show, which leaves out one that is ringing: the system shows that.
  var shownCall: OngoingCall? { call?.phase == .ringing ? nil : call }

  /// The instructions of calls that are over, which no session has yet taken.
  var leftovers: [UnsentInstruction] { unsent.instructions.leftovers(besides: call?.id) }

  private let unsent: UnsentInstructionStore
  @ObservationIgnored private let link: HelperLink
  @ObservationIgnored private let services: AppServices
  @ObservationIgnored private let center = CallCenter()
  @ObservationIgnored private let push = PushRegistration()
  @ObservationIgnored private let relay: RelayEnrollment
  @ObservationIgnored private var voice: (any CallVoice)?
  @ObservationIgnored private var pendingAction: CXCallAction?
  @ObservationIgnored private var deadline: Task<Void, Never>?
  @ObservationIgnored private let tone = CallTone()
  @ObservationIgnored private var toneDelay: Task<Void, Never>?
  @ObservationIgnored private var pushToken: String?
  @ObservationIgnored private var alertToken: String?

  /// Whether the connected helper rings with a push key of its own, for which it needs the tokens.
  @ObservationIgnored private var sharesTokens = false

  /// The session the next call the person places is to be about, if they named one.
  @ObservationIgnored private var requestedSubject: SessionKey?

  private var relayRegistration: RelayRegistration {
    RelayRegistration(
      pushToken: pushToken,
      alertToken: alertToken,
      environment: ProvisioningProfile.pushEnvironment
    )
  }

  init(link: HelperLink, services: AppServices) {
    self.link = link
    self.services = services
    unsent = UnsentInstructionStore(file: services.unsentInstructionsFile)
    relay = RelayEnrollment(requestGrant: services.requestGrant)
  }

  /// Gets ready for calls; called once at launch.
  func start() {
    VoiceConnection.deferAudioToCallInterface()
    center.onAction = { [weak self] in self?.perform($0) }
    center.onAudio = VoiceConnection.setAudio(active:)
    push.onToken = { [weak self] token in
      guard let self else { return }
      pushToken = token
      updateRegistration()
    }
    push.onCall = { [weak self] announcement, reported in
      guard let self else {
        reported()
        return
      }
      ring(for: announcement, reported: reported)
    }
    link.onConnecting = { [weak self] in
      self?.sharesTokens = false
      self?.relay.leaveRelay()
      self?.sendRegistration()
    }
    relay.onGrant = { [weak self] in self?.sendRegistration() }
    Task { await unsent.keepPurged() }
  }

  /// Lets the paired Mac ring the phone.
  func register() {
    push.start()
    updateRegistration()
  }

  /// Keeps any Mac from ringing the phone.
  ///
  /// - Returns: The word to leave with the helper, which otherwise goes on trying to ring.
  func unregister() -> PhoneMessage {
    push.stop()
    relay.reset()
    sharesTokens = false
    (pushToken, alertToken) = (nil, nil)
    return .registered(PhoneRegistration(name: UIDevice.current.name, pushToken: nil))
  }

  /// Tells the helper where to send notifications.
  func register(alertToken: String) {
    self.alertToken = alertToken
    updateRegistration()
  }

  /// Calls the agent, as the person asked from the app.
  ///
  /// - Parameter subject: The session to talk about, when they named one.
  func placeCall(about subject: SessionKey? = nil) async {
    guard call == nil else { return }
    failure = nil
    requestedSubject = subject
    if CallCenter.hostsOutgoingCalls {
      do {
        try await center.startOutgoing(CallID(), to: Self.agentName)
      } catch {
        failure = .couldNotStart
      }
    } else {
      startUnhosted(CallID())
    }
  }

  func hangUp() async {
    guard let call else { return }
    if call.isHostedBySystem { await center.hangUp(call.id) } else { hangUpUnhosted(call) }
  }

  func toggleMute() async {
    guard let call else { return }
    if call.isHostedBySystem {
      await center.setMuted(!call.isMuted, in: call.id)
    } else {
      setMuted(!call.isMuted)
    }
  }

  func toggleSpeaker() {
    guard let call else { return }
    voice?.setSpeaker(on: !call.isOnSpeaker)
  }

  private func updateRegistration() {
    relay.enroll(relayRegistration)
    sendRegistration()
  }

  private func sendRegistration() {
    let registration = PhoneRegistration(
      name: UIDevice.current.name,
      pushToken: pushToken,
      alertToken: alertToken,
      relayGrant: relay.grant(for: relayRegistration)
    )
    link.registration = sharesTokens ? registration : registration.withholdingTokens
  }

  /// Handles the helper's word on a call.
  func receive(_ message: HelperMessage) {
    switch message {
      case let .connected(id, sdp): connect(id, answer: sdp)
      case let .cancelled(id, reason): end(id, because: reason)
      case let .discussing(id, session): if call?.id == id { call?.discuss(session) }
      case .sessions: resendUnsent()
      case let .drafted(id, draft):
        if call?.id == id { call?.take(draft) }
        unsent.change { $0.take(draft, in: id, for: call?.id == id ? call?.subject : nil) }
      case let .sent(id, draft):
        let sent = draft ?? (call?.id == id ? call?.draft?.id : nil)
        if call?.id == id { call?.confirmSent(draft) }
        if let sent { unsent.change { $0.remove(sent) } }
      case let .notSent(id, draft):
        if call?.id == id { call?.refuse(draft) }
        unsent.change { $0.markRefused(draft) }
      case let .withdrawn(id, draft):
        if call?.id == id { call?.withdraw(draft) }
        unsent.change { $0.remove(draft) }
      case let .lull(id, lull):
        guard call?.id == id else { return }
        call?.lull = lull
        markSilence()
      case .relay(let url):
        sharesTokens = false
        relay.use(url)
        updateRegistration()
      case .tokensNeeded:
        sharesTokens = true
        relay.leaveRelay()
        sendRegistration()
      case .reachable, .carrying, .voiced: break
    }
  }
}

// MARK: - The drafted instruction

extension CallController {
  /// Sends the draft on the person’s tap, after Face ID when the instruction calls for it.
  ///
  /// The call's ``OngoingCall/delivery`` tells how it goes. A tap while the draft is already on its
  /// way does nothing.
  func send(_ draft: InstructionDraft) async {
    guard let id = call?.id, call?.draft == draft, let attempt = call?.delivery?.begin() else {
      return
    }
    let isAuthenticated = draft.needsTap ? await services.authenticate() : false
    guard isAuthenticated || !draft.needsTap else {
      call?.delivery?.fail(attempt, because: .notAuthenticated)
      return
    }
    guard call?.delivery?.isUnderWay(attempt) == true else { return }
    unsent.change { $0.markSending(draft.id) }
    Task { await awaitConfirmation(of: attempt) }
    // Noted before the send, because the connection can drop while the tap is being written.
    call?.delivery?.handOver(attempt)
    if await !link.sendNow(.sendTapped(id, draft: draft.id, isAuthenticated: isAuthenticated)) {
      call?.delivery?.fail(attempt, because: .helperUnreachable)
    }
  }

  /// Sends an instruction left over from a call that is over, after Face ID when it calls for it.
  /// One that needs no Face ID goes as soon as the helper is reached, if it is out of reach now.
  func sendLeftover(_ instruction: UnsentInstruction) async {
    let needsTap = instruction.draft.needsTap
    let isAuthenticated = needsTap ? await services.authenticate() : false
    guard isAuthenticated || !needsTap else { return }
    unsent.change { $0.markSending(instruction.id) }
    _ = await link.sendNow(
      .sendTapped(instruction.call, draft: instruction.id, isAuthenticated: isAuthenticated)
    )
  }

  func discard(_ instruction: UnsentInstruction) {
    unsent.change { $0.remove(instruction.id) }
  }

  /// Sends again, now that the helper is reached, what the person already said to send.
  private func resendUnsent() {
    for instruction in unsent.instructions.toResend {
      link.send(.sendTapped(instruction.call, draft: instruction.id, isAuthenticated: false))
    }
  }

  /// Gives up on an instruction that was on its way when the connection to the helper dropped.
  func loseHelper() {
    call?.delivery?.loseHelper()
  }

  private func awaitConfirmation(of attempt: InstructionDelivery.Attempt) async {
    try? await Task.sleep(for: Self.usualConfirmation)
    call?.delivery?.keepWaiting(for: attempt)
    try? await Task.sleep(for: Self.confirmationLimit)
    call?.delivery?.fail(attempt, because: .unconfirmed)
  }
}

// MARK: - Starting

extension CallController {
  private func ring(for announcement: CallAnnouncement?, reported: @escaping () -> Void) {
    guard let announcement else {
      reportStrayCall(reported: reported)
      return
    }
    center.reportIncoming(announcement) { [self] isRinging, wasFiltered in
      if isRinging {
        begin(announcement.call, phase: .ringing, limit: Self.ringLimit, onTimeout: .unanswered)
      } else {
        link.send(.ended(announcement.call, wasFiltered ? .filtered : .failed))
      }
      reported()
    }
  }

  /// Reports and at once ends a call for a push that names none, as the system requires of every push.
  private func reportStrayCall(reported: @escaping () -> Void) {
    let stray = CallAnnouncement(call: CallID(), caller: Self.agentName)
    center.reportIncoming(stray) { [self] _, _ in
      center.reportEnded(stray.call, reason: .failed)
      reported()
    }
  }

  private func begin(
    _ id: CallID,
    phase: OngoingCall.Phase,
    subject: SessionKey? = nil,
    limit: Duration,
    onTimeout ending: CallEnding
  ) {
    call = OngoingCall(id: id, phase: phase, subject: subject)
    setDeadline(limit, for: id, ending: ending)
    prepareVoice(for: id)
  }

  /// Makes the WebRTC offer while the phone rings, so answering connects sooner.
  private func prepareVoice(for id: CallID) {
    let voice = services.makeVoice()
    voice.onCaption = { [weak self] speaker, text in
      guard let self, call?.id == id else { return }
      call?.append(text, from: speaker)
      markSilence()
    }
    voice.onFalter = { [weak self] isFaltering in
      guard let self, call?.id == id else { return }
      call?.isReconnecting = isFaltering
      markSilence()
    }
    voice.onDisconnect = { [weak self] wasLost in
      self?.fail(id, reason: .remoteEnded, explanation: wasLost ? .connectionLost : nil)
    }
    voice.onSpeakerChange = { [weak self] in self?.call?.isOnSpeaker = $0 }
    call?.offersSpeaker = voice.offersSpeaker
    self.voice = voice
    Task {
      do {
        let offer = try await voice.makeOffer()
        if call?.id == id { link.send(.offered(id, sdp: offer)) }
      } catch {
        fail(id, reason: .failed, explanation: .couldNotConnect)
      }
    }
  }
}

// MARK: - What the person does in the call interface

extension CallController {
  private func perform(_ action: CallCenter.Action) {
    switch action {
      case .start(let action): start(action)
      case .answer(let action): answer(action)
      case .end(let action): end(action)
      case .mute(let action): mute(action)
      case .reset: tearDown()
    }
  }

  private func start(_ action: CXStartCallAction) {
    link.send(.callRequested(action.callUUID, about: requestedSubject))
    begin(
      action.callUUID,
      phase: .connecting,
      subject: requestedSubject,
      limit: Self.connectLimit,
      onTimeout: .failed
    )
    awaitConnection(holding: action)
    center.reportConnecting(action.callUUID)
  }

  private func answer(_ action: CXAnswerCallAction) {
    guard call?.id == action.callUUID else {
      action.fail()
      return
    }
    call?.answer()
    setDeadline(Self.connectLimit, for: action.callUUID, ending: .failed)
    awaitConnection(holding: action)
    link.send(.answered(action.callUUID))
  }

  /// Holds the action open until the voice session connects, so the call interface shows it connecting.
  private func awaitConnection(holding action: CXCallAction) {
    voice?.prepareAudioSession()
    pendingAction = action
  }

  private func end(_ action: CXEndCallAction) {
    if let call, call.id == action.callUUID {
      link.send(.ended(call.id, call.phase == .ringing ? .declined : .hungUp))
      unsent.change { $0.abandon(call: call.id) }
      tearDown()
    }
    action.fulfill()
  }

  private func mute(_ action: CXSetMutedCallAction) {
    setMuted(action.isMuted)
    action.fulfill()
  }

  private func setMuted(_ isMuted: Bool) {
    voice?.isMuted = isMuted
    call?.isMuted = isMuted
  }
}

// MARK: - Calls only the app shows

extension CallController {
  private func startUnhosted(_ id: CallID) {
    link.send(.callRequested(id, about: requestedSubject))
    begin(
      id,
      phase: .connecting,
      subject: requestedSubject,
      limit: Self.connectLimit,
      onTimeout: .failed
    )
    call?.isHostedBySystem = false
    voice?.prepareAudioSession()
  }

  private func hangUpUnhosted(_ call: OngoingCall) {
    link.send(.ended(call.id, .hungUp))
    tearDown()
  }
}

// MARK: - Connecting and ending

extension CallController {
  private func connect(_ id: CallID, answer: String) {
    guard call?.id == id, let voice else { return }
    Task {
      do {
        try await voice.accept(answer: answer)
        guard call?.id == id else { return }
        deadline?.cancel()
        pendingAction?.fulfill()
        if pendingAction is CXStartCallAction { center.reportConnected(id) }
        pendingAction = nil
        if call?.isHostedBySystem == false { voice.setOwnAudioSession(active: true) }
        call?.connect()
        markSilence()
      } catch {
        fail(id, reason: .failed, explanation: .couldNotConnect)
      }
    }
  }

  private func end(_ id: CallID, because reason: CallCancellation) {
    guard call?.id == id else { return }
    explain(CallFailure(reason))
    pendingAction?.fail()
    reportEnded(id, reason: reason.systemReason)
    tearDown()
  }

  /// Ends a call that went wrong on the phone's side and tells the helper.
  ///
  /// - Parameter explanation: What to tell the person, if there is anything they need to know.
  private func fail(
    _ id: CallID,
    reason: CXCallEndedReason,
    ending: CallEnding = .failed,
    explanation: CallFailure?
  ) {
    guard call?.id == id else { return }
    explain(explanation)
    pendingAction?.fail()
    reportEnded(id, reason: reason)
    link.send(.ended(id, ending))
    tearDown()
  }

  /// Tells the person why their call ended, unless they had yet to answer it or have left the app.
  private func explain(_ failure: CallFailure?) {
    guard let call, call.phase != .ringing, UIApplication.shared.applicationState != .background
    else { return }
    self.failure = failure
  }

  private func reportEnded(_ id: CallID, reason: CXCallEndedReason) {
    if call?.isHostedBySystem == true { center.reportEnded(id, reason: reason) }
  }

  private func setDeadline(_ limit: Duration, for id: CallID, ending: CallEnding) {
    deadline?.cancel()
    deadline = Task {
      try? await Task.sleep(for: limit)
      guard !Task.isCancelled else { return }
      fail(
        id,
        reason: ending == .unanswered ? .unanswered : .failed,
        ending: ending,
        explanation: .couldNotConnect
      )
    }
  }

  /// Stops any sound for a silence, and starts the one the call’s silence calls for once neither
  /// side has spoken for a moment.
  private func markSilence() {
    toneDelay?.cancel()
    tone.play(nil)
    guard call?.silence != nil else { return }
    toneDelay = Task {
      guard (try? await Task.sleep(for: Self.quietBeforeTone)) != nil else { return }
      tone.play(call?.silence)
    }
  }

  private func tearDown() {
    if call?.isHostedBySystem == false { voice?.setOwnAudioSession(active: false) }
    toneDelay?.cancel()
    tone.play(nil)
    deadline?.cancel()
    deadline = nil
    voice?.close()
    voice = nil
    pendingAction = nil
    call = nil
  }
}

extension CallCancellation {
  /// How the system's call interface describes the helper ending a call.
  fileprivate var systemReason: CXCallEndedReason {
    switch self {
      case .unanswered: .unanswered
      case .returnedToMac, .answeredElsewhere: .answeredElsewhere
      case .declinedElsewhere: .declinedElsewhere
      case .voiceUnavailable, .busy, .spendingLimitReached: .failed
      case .noLongerNeeded, .voiceEnded, .instructionSent, .phoneUnreachable: .remoteEnded
    }
  }
}
