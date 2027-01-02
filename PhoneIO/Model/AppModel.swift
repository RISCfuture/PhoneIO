import Foundation
import Observation
import PhoneIOCore
import UIKit

/// The app's state: which Mac it is paired with, what that Mac reports, and the call under way.
@Observable
final class AppModel {
  private static let refreshPoll: Duration = .milliseconds(100)

  private(set) var pairing: PairingInvitation? {
    didSet { watch.share(pairing) }
  }

  /// The agent sessions the Mac last reported, which may be out of date: see ``sessionsLastSeen``.
  private(set) var sessions: [SessionSummary] = []

  /// When the Mac was last known to vouch for ``sessions``; `nil` while it keeps them current.
  ///
  /// It is set as the connection drops and cleared once the Mac reports its sessions again, which
  /// is a moment after it is reached.
  private(set) var sessionsLastSeen: LastSeen?

  /// Whether the app is asking the Mac for its sessions, or trying to reach it, because the person
  /// wants it to.
  private(set) var isRefreshing = false

  /// The Mac a link asks to pair with, until the person agrees or declines.
  private(set) var proposedPairing: PairingInvitation?

  /// Why the last pairing link could not be used.
  var pairingFailure: PairingError?

  /// Whether the person has kept the app from hearing them.
  private(set) var isMicrophoneDenied = false

  /// Whether the person has kept the app from showing notifications.
  private(set) var areNotificationsDenied = false

  /// Whether to ask the person about sending crash reports.
  var asksAboutCrashReports = false

  /// How the phone checks who is sending an instruction that calls for it, as of the latest one
  /// drafted.
  private(set) var authenticationMethod: AuthenticationMethod

  let link: HelperLink
  let calls: CallController

  @ObservationIgnored private let services: AppServices
  @ObservationIgnored private let alerts = AlertRegistration()
  @ObservationIgnored private let watch = WatchHandoff()
  // periphery:ignore - holds the observers' tokens for as long as the model lives
  @ObservationIgnored private var lockStateObservers: [any NSObjectProtocol] = []
  @ObservationIgnored private var reportCount = 0

  /// Whether something needs the whole screen, so that whatever covers it should make way.
  var needsAttention: Bool { calls.shownCall != nil || proposedPairing != nil }

  /// What the person has to put right, the most pressing first.
  var notices: [Notice] {
    [
      link.isUnreachable ? pairing.map { .macUnreachable(name: $0.displayName) } : nil,
      isMicrophoneDenied ? .microphoneDenied : nil,
      areNotificationsDenied ? .notificationsDenied : nil
    ].compactMap(\.self)
  }

  init(services: AppServices) {
    self.services = services
    link = HelperLink(openSocket: services.openSocket)
    calls = CallController(link: link, services: services)
    pairing = services.pairings.invitation
    authenticationMethod = services.authenticationMethod()
    link.onMessage = { [weak self] in self?.receive($0) }
    link.onDrop = { [weak self] in self?.loseMac() }
  }

  /// Gets ready for calls and notifications and connects to the paired Mac; called once at launch.
  func start() {
    calls.start()
    alerts.onCallBack = { [weak self] in self?.callAgent(about: $0) }
    alerts.start()
    followLockState()
    watch.share(pairing)
    connect()
    apply(LaunchOptions())
  }

  /// Connects to the paired Mac, if there is one, and lets it ring the phone.
  func connect() {
    guard let pairing else { return }
    calls.register()
    if services.showsNotifications { alerts.register() }
    link.start(with: pairing)
  }

  /// Keeps the helper told whether the phone is unlocked, which decides if a spoken yes may send.
  private func followLockState() {
    link.isUnlocked = UIApplication.shared.isProtectedDataAvailable
    lockStateObservers = [
      (UIApplication.protectedDataDidBecomeAvailableNotification, true),
      (UIApplication.protectedDataWillBecomeUnavailableNotification, false)
    ].map { name, isUnlocked in
      NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [link] _ in
        MainActor.assumeIsolated { link.isUnlocked = isUnlocked }
      }
    }
  }

  /// Pairs at once with the Mac a test run names, and calls the agent if it asks for that.
  private func apply(_ options: LaunchOptions) {
    if let link = options.pairingLink {
      open(link)
      proposedPairing.map(acceptPairing)
    }
    if options.callsOnLaunch { callAgent() }
  }

  private func receive(_ message: HelperMessage) {
    if case .sessions(let sessions) = message {
      (self.sessions, sessionsLastSeen) = (sessions, nil)
      reportCount += 1
    }
    if case .drafted = message { authenticationMethod = services.authenticationMethod() }
    if case let .reachable(direct, relay) = message { reachMac(directlyAt: direct, through: relay) }
    calls.receive(message)
  }

  /// Remembers how the Mac says it can be reached, for the next time the phone connects. A
  /// direct address that isn't secure is taken for none, and a relay that isn't secure is
  /// passed over.
  private func reachMac(directlyAt endpoint: URL?, through relay: URL?) {
    guard let pairing, !pairing.isWithSimulatorsOwnMac else { return }
    let updated = pairing.reached(
      directlyAt: endpoint.flatMap { $0.scheme == "wss" ? $0 : nil },
      through: relay.map { $0.scheme == "https" ? $0 : pairing.linkRelay }
    )
    guard updated != pairing else { return }
    services.pairings.invitation = updated
    self.pairing = updated
    link.adopt(updated)
  }

  /// Notes that what the Mac last reported is no longer kept current.
  private func loseMac() {
    sessionsLastSeen = sessionsLastSeen ?? LastSeen(date: link.lastHeardAt)
    calls.loseHelper()
  }

  /// Asks the Mac for its sessions again, or tries at once to reach it when it is out of reach.
  ///
  /// It returns once the sessions arrive or the attempt fails, and at once if one is under way.
  func refresh() async {
    guard !isRefreshing else { return }
    isRefreshing = true
    defer { isRefreshing = false }
    let (seen, deadline) = (reportCount, ContinuousClock.now + HelperLink.attemptLimit)
    link.refresh()
    while reportCount == seen, link.state != .disconnected, ContinuousClock.now < deadline,
      !Task.isCancelled
    {
      try? await Task.sleep(for: Self.refreshPoll)
    }
  }

  /// Calls the agent.
  ///
  /// - Parameter subject: The session to talk about; when `nil`, the one that is waiting, or
  ///   whichever the Mac chooses when several are.
  func callAgent(about subject: SessionKey? = nil) {
    let subject = subject ?? sessions.onlyWaiting?.key
    Task { await calls.placeCall(about: subject) }
  }
}

// MARK: - Pairing

extension AppModel {
  /// Proposes pairing with the Mac a `phoneio:` link names.
  ///
  /// Any app or web page can open such a link, so nothing is paired until the person agrees, and a
  /// link that arrives while they are being asked about another is dropped.
  func open(_ url: URL) {
    guard proposedPairing == nil else { return }
    do {
      proposedPairing = try PairingInvitation(url: url)
    } catch {
      pairingFailure = error
    }
  }

  /// Pairs with the Mac the person was asked about, and with no other.
  func acceptPairing(with invitation: PairingInvitation) {
    guard invitation == proposedPairing else { return }
    proposedPairing = nil
    pair(with: invitation)
  }

  func declineProposedPairing() {
    proposedPairing = nil
  }

  /// Forgets the Mac and keeps it from ringing the phone.
  func unpair() {
    link.stop(saying: calls.unregister())
    alerts.unregister()
    services.pairings.invitation = nil
    pairing = nil
    (sessions, sessionsLastSeen) = ([], nil)
  }

  private func pair(with invitation: PairingInvitation) {
    link.stop()
    services.pairings.invitation = invitation
    pairing = invitation
    (sessions, sessionsLastSeen) = ([], nil)
    connect()
  }
}

// MARK: - Permissions

extension AppModel {
  /// Asks, one after another, for what calls need and then about crash reports, passing over
  /// anything the person has already answered.
  func askForPermissions() async {
    if services.showsNotifications { await alerts.requestPermission() }
    _ = await services.requestMicrophone()
    await checkPermissions()
    asksAboutCrashReports = services.needsCrashReportConsent()
  }

  /// Notices when the person has changed a permission in Settings.
  func checkPermissions() async {
    isMicrophoneDenied = services.isMicrophoneDenied()
    areNotificationsDenied = await services.areNotificationsDenied()
  }
}
