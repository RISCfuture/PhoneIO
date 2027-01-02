import AVFAudio
import CallKit
import Observation
import PhoneIOCore
import WatchKit

/// Carries a call from the push or tap that starts it to its end.
@Observable
final class WatchCallController {
  private static let agentName = "PhoneIO"
  private static let ringLimit: Duration = .seconds(55)
  private static let connectLimit: Duration = .seconds(20)

  private(set) var call: WatchCall?

  /// Why the last call ended without the person’s doing, until they dismiss the explanation.
  var failure: WatchCallFailure?

  /// The call for the app to show, which leaves out one that is ringing: the system shows that.
  var shownCall: WatchCall? { call?.phase == .ringing ? nil : call }

  @ObservationIgnored private let pairing: WatchPairing
  @ObservationIgnored private let center = WatchCallCenter()
  @ObservationIgnored private let link = WatchLink()
  @ObservationIgnored private let push = PushRegistration()
  @ObservationIgnored private let relay = RelayEnrollment {
    try await RelayEnrollment.post($1, to: $0)
  }
  @ObservationIgnored private var voice: WatchVoice?
  @ObservationIgnored private var speaking: Task<Void, Never>?
  @ObservationIgnored private var deadline: Task<Void, Never>?
  @ObservationIgnored private var pendingAnswer: CXAnswerCallAction?
  @ObservationIgnored private var pushToken: String?

  /// Whether the connected helper rings with a push key of its own, for which it needs the token.
  @ObservationIgnored private var sharesToken = false

  /// Whether the app is on screen, which keeps the link open between calls.
  @ObservationIgnored private var isInUse = false

  private var relayRegistration: RelayRegistration {
    RelayRegistration(
      pushToken: pushToken,
      alertToken: nil,
      environment: ProvisioningProfile.pushEnvironment,
      device: .watch
    )
  }

  private var registration: PhoneRegistration {
    let registration = PhoneRegistration(
      name: WKInterfaceDevice.current().name,
      pushToken: pushToken,
      relayGrant: relay.grant(for: relayRegistration)
    )
    return sharesToken ? registration : registration.withholdingTokens
  }

  init(pairing: WatchPairing) {
    self.pairing = pairing
  }

  /// Gets ready for calls; called once at launch.
  func start() {
    center.onAction = { [weak self] in self?.perform($0) }
    center.onAudio = { [weak self] isActive in
      if isActive { self?.startVoice() } else { self?.stopVoice() }
    }
    push.onToken = { [weak self] token in
      self?.pushToken = token
      self?.updateRegistration()
    }
    push.onCall = { [weak self] announcement, reported in
      guard let self else {
        reported()
        return
      }
      ring(for: announcement, reported: reported)
    }
    link.registration = { [weak self] in
      self?.registration ?? PhoneRegistration(name: "", pushToken: nil)
    }
    link.isUnlocked = { WatchLockState.isUnlocked }
    link.onMessage = { [weak self] in self?.receive($0) }
    link.onDrop = { [weak self] in self?.loseHelper() }
    relay.onGrant = { [weak self] in self?.sendRegistration() }
    pairing.onChange = { [weak self] in self?.followPairing() }
    followPairing()
  }

  /// Keeps the link to the helper open while the app is on screen, so the Mac can learn how to
  /// ring the watch.
  func setInUse(_ isInUse: Bool) {
    self.isInUse = isInUse
    if isInUse {
      openLink()
      askForMicrophoneIfPaired()
    } else if call == nil {
      link.close()
    }
  }

  /// Asks ahead of the first call, because a ring can't wait for the answer.
  private func askForMicrophoneIfPaired() {
    guard pairing.invitation != nil else { return }
    Task { _ = await AVAudioApplication.requestRecordPermission() }
  }

  /// Calls the agent on the paired Mac.
  func placeCall() async {
    guard call == nil, pairing.invitation != nil else { return }
    failure = nil
    guard await AVAudioApplication.requestRecordPermission() else {
      failure = .microphoneDenied
      return
    }
    let id = CallID()
    call = WatchCall(id: id)
    do {
      try WatchVoice.prepareAudioSession()
      try await center.startOutgoing(id, to: Self.agentName)
    } catch {
      call = nil
      failure = .couldNotStart
    }
  }

  func hangUp() async {
    guard let id = call?.id else { return }
    await center.hangUp(id)
  }

  func toggleMute() async {
    guard let call else { return }
    await center.setMuted(!call.isMuted, in: call.id)
  }

  /// Tells the helper to send the drafted instruction, if a tap on the watch is enough for it.
  func sendDraft() async {
    guard let id = call?.id, let draft = call?.draft, !draft.needsTap,
      call?.beginSending() == true
    else { return }
    await link.send(.sendTapped(id, draft: draft.id, isAuthenticated: false))
  }
}

// MARK: - Leave to ring

extension WatchCallController {
  /// Lets the paired Mac ring the watch, and keeps any other from doing so.
  private func followPairing() {
    if pairing.invitation == nil {
      push.stop()
      relay.reset()
      link.close()
      (pushToken, sharesToken) = (nil, false)
    } else {
      push.start()
      if isInUse { openLink() }
    }
  }

  private func openLink() {
    guard let invitation = pairing.invitation, !link.isOpen else { return }
    sharesToken = false
    relay.leaveRelay()
    link.open(to: invitation)
  }

  private func updateRegistration() {
    relay.enroll(relayRegistration)
    sendRegistration()
  }

  private func sendRegistration() {
    guard link.isEstablished else { return }
    Task { await link.send(.registered(registration)) }
  }
}

// MARK: - A call's life

extension WatchCallController {
  private func ring(for announcement: CallAnnouncement?, reported: @escaping () -> Void) {
    guard let announcement, call == nil, pairing.invitation != nil else {
      reportStrayCall(reported: reported)
      return
    }
    openLink()
    center.reportIncoming(announcement) { [self] isRinging, wasFiltered in
      if isRinging {
        call = WatchCall(id: announcement.call, phase: .ringing)
        setDeadline(Self.ringLimit, for: announcement.call, ending: .unanswered)
      } else {
        Task {
          await link.send(.ended(announcement.call, wasFiltered ? .filtered : .failed))
          closeLinkIfIdle()
        }
      }
      reported()
    }
  }

  /// Reports and at once ends a call for a push the watch can't take, as the system requires of
  /// every push.
  private func reportStrayCall(reported: @escaping () -> Void) {
    let stray = CallAnnouncement(call: CallID(), caller: Self.agentName)
    center.reportIncoming(stray) { [self] _, _ in
      center.reportEnded(stray.call, reason: .failed)
      reported()
    }
  }

  private func perform(_ action: WatchCallCenter.Action) {
    switch action {
      case .start(let action): start(action)
      case .answer(let action): answer(action)
      case .end(let action):
        close(telling: call?.phase == .ringing ? .declined : .hungUp)
        action.fulfill()
      case .mute(let action):
        call?.isMuted = action.isMuted
        voice?.isMuted = action.isMuted
        action.fulfill()
    }
  }

  private func start(_ action: CXStartCallAction) {
    guard let id = call?.id, id == action.callUUID, pairing.invitation != nil else {
      action.fail()
      return
    }
    action.fulfill()
    center.reportConnecting(id)
    openLink()
    Task {
      await link.send(.callRequested(id))
      await link.send(.joined(id))
    }
    setDeadline(Self.connectLimit, for: id, ending: .failed)
  }

  private func answer(_ action: CXAnswerCallAction) {
    guard let id = call?.id, id == action.callUUID,
      (try? WatchVoice.prepareAudioSession()) != nil
    else {
      action.fail()
      return
    }
    call?.phase = .connecting
    pendingAnswer = action
    Task {
      await link.send(.unlocked(WatchLockState.isUnlocked))
      await link.send(.answered(id))
      await link.send(.joined(id))
    }
    setDeadline(Self.connectLimit, for: id, ending: .failed)
  }

  private func receive(_ message: HelperMessage) {
    switch message {
      case .relay(let url):
        sharesToken = false
        relay.use(url)
        updateRegistration()
      case .tokensNeeded:
        sharesToken = true
        relay.leaveRelay()
        sendRegistration()
      default:
        if let id = call?.id { receive(message, about: id) }
    }
  }

  /// Handles the helper's word on the call under way.
  private func receive(_ message: HelperMessage, about id: CallID) {
    switch message {
      case .carrying(id):
        call?.phase = .talking
        deadline?.cancel()
        if let pendingAnswer {
          pendingAnswer.fulfill()
          self.pendingAnswer = nil
        } else {
          center.reportConnected(id)
        }
      case .voiced(id, let packets): voice?.play(packets)
      case .cancelled(id, let cancellation): end(id, because: cancellation)
      case .drafted(id, let draft): call?.take(draft)
      case .sent(id, let draft): call?.confirmSent(draft)
      case .notSent(id, let draft): call?.refuse(draft)
      case .withdrawn(id, let draft): call?.withdraw(draft)
      case .lull(id, let lull): call?.lull = lull
      default: break
    }
  }

  private func startVoice() {
    guard let call, voice == nil else { return }
    do {
      let voice = try WatchVoice()
      try voice.start()
      voice.isMuted = call.isMuted
      self.voice = voice
      speaking = Task { [heard = voice.heard, id = call.id] in
        for await packets in heard { await link.send(.spoke(id, packets)) }
      }
    } catch {
      fail(call.id, because: .couldNotStart)
    }
  }

  private func stopVoice() {
    speaking?.cancel()
    voice?.stop()
    voice = nil
  }

  private func setDeadline(_ limit: Duration, for id: CallID, ending: CallEnding) {
    deadline?.cancel()
    deadline = Task {
      guard (try? await Task.sleep(for: limit)) != nil, call?.id == id else { return }
      if ending == .unanswered {
        center.reportEnded(id, reason: .unanswered)
        close(telling: .unanswered)
      } else {
        fail(id, because: .couldNotConnect)
      }
    }
  }

  /// Ends the call because the link to the helper dropped.
  private func loseHelper() {
    guard let call else { return }
    fail(call.id, because: call.phase == .talking ? .connectionLost : .couldNotConnect)
  }

  /// Ends the call because the helper did.
  private func end(_ id: CallID, because cancellation: CallCancellation) {
    guard let call, call.id == id else { return }
    failure = WatchCallFailure(cancellation, while: call.phase)
    center.reportEnded(id, reason: cancellation.systemReason)
    close(telling: nil)
  }

  /// Ends a call that went wrong on the watch's side and tells the helper, unless the watch had
  /// yet to answer, which leaves the person's other handset ringing.
  private func fail(_ id: CallID, because failure: WatchCallFailure) {
    guard let call, call.id == id else { return }
    if call.phase != .ringing { self.failure = failure }
    center.reportEnded(id, reason: .failed)
    close(telling: .failed)
  }

  /// Lets go of the call, telling the helper how it ended unless the helper ended it.
  private func close(telling ending: CallEnding?) {
    guard let id = call?.id else { return }
    call = nil
    deadline?.cancel()
    pendingAnswer?.fail()
    pendingAnswer = nil
    stopVoice()
    Task {
      if let ending { await link.send(.ended(id, ending)) }
      closeLinkIfIdle()
    }
  }

  private func closeLinkIfIdle() {
    if call == nil, !isInUse { link.close() }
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
