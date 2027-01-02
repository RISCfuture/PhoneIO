import Foundation
import PhoneIOCore

/// Everything the running helper is made of.
public struct HelperServices: Sendable {
  public let paths: HelperPaths
  public let registry: SessionRegistry
  public let settings: SettingsStore
  public let secrets: any SecretStore
  public let link: PhoneLink
  public let calls: CallCoordinator
  public let away: AwayMonitor

  private let drafts: DraftLedger

  /// The way the phone reaches the link without a relay, when there is one.
  public let directPath: DirectPath

  /// Assembles a helper from the services it relies on.
  ///
  /// - Parameters:
  ///   - paths: Where the helper keeps its files and its socket.
  ///   - registry: The record of live agent sessions.
  ///   - settings: Where the person's settings are kept.
  ///   - secrets: Where the helper's secrets are kept.
  ///   - push: What rings and notifies the phone.
  ///   - voice: What holds the voice conversations, on the phone or rehearsed.
  ///   - presence: What tells whether the person is at the Mac.
  ///   - classifier: What judges what a finished turn leaves the person to do.
  ///   - directPath: The way the phone reaches the link without a relay.
  public init(
    paths: HelperPaths,
    registry: SessionRegistry = .init(),
    settings: SettingsStore,
    secrets: any SecretStore,
    push: any PushSending & PhoneNotifying,
    voice: any VoiceService & VoiceCarrying,
    presence: any PresenceSensing,
    classifier: any TurnClassifying,
    directPath: DirectPath = .init()
  ) {
    self.paths = paths
    self.directPath = directPath
    self.registry = registry
    self.settings = settings
    self.secrets = secrets
    link = PhoneLink()
    drafts = DraftLedger(paths: paths)
    calls = CallCoordinator(
      link: link,
      settings: settings,
      registry: registry,
      push: push,
      voice: voice,
      ledger: SpendingLedger(paths: paths),
      drafts: drafts
    )
    away = AwayMonitor(
      registry: registry,
      calls: calls,
      presence: presence,
      classifier: classifier,
      notifier: push,
      settings: settings
    )
  }

  /// The helper as it runs for real: Keychain secrets, Apple's push service and OpenAI's voice.
  public static func live(paths: HelperPaths = .standard) -> Self {
    let settings = SettingsStore(paths: paths)
    let secrets = KeychainSecretStore()
    return .init(
      paths: paths,
      registry: SessionRegistry(outbox: InstructionOutbox(paths: paths)),
      settings: settings,
      secrets: secrets,
      push: ConfiguredPushSender(settings: settings, secrets: secrets),
      voice: OpenAILiveVoice(settings: settings, secrets: secrets),
      presence: AbsentPresence.isRequested ? AbsentPresence() : SystemPresence(),
      classifier: OpenAITurnClassifier(settings: settings, secrets: secrets),
      directPath: DirectPath(publisher: Tailscale(), settings: settings) {
        (try? secrets.read(.pairingToken)) != nil
      }
    )
  }

  /// Serves the agents, the CLI and the phone until the task is cancelled.
  ///
  /// - Parameter servesPhone: Whether to listen for the phone, on the loopback port and at the
  ///   relay.
  /// - Throws: ``HelperServerError/alreadyRunning`` when another helper answers on the socket.
  public func run(servesPhone: Bool = true) async throws {
    try paths.prepareDirectory()
    let port = await settings.settings.phoneLinkPort
    try await withThrowingTaskGroup(of: Void.self) { group in
      group.addTask { try await HelperServer(services: self).run() }
      if servesPhone {
        group.addTask { try await PhoneLinkServer(link: link, secrets: secrets, port: port).run() }
        group.addTask {
          await RelayLinkServer(link: link, secrets: secrets, settings: settings).run()
        }
        group.addTask {
          await RelayLinkServer(link: link, secrets: secrets, settings: settings, handset: .watch)
            .run()
        }
        group.addTask { await directPath.run() }
        group.addTask { await tellPhoneOfWaysToReachLink() }
      }
      group.addTask { await calls.run() }
      group.addTask { await away.run() }
      group.addTask { await showSessionsOnPhone() }
      group.addTask { await drafts.keepPurged() }
      group.addTask { await registry.keepOutboxPurged() }
      try await group.next()
      group.cancelAll()
    }
  }

  /// Tells the phone how to reach the link, as it connects and whenever a way changes, so a
  /// phone that came through the relay can come straight next time.
  private func tellPhoneOfWaysToReachLink() async {
    await withTaskGroup(of: Void.self) { group in
      group.addTask {
        for await _ in directPath.updates() { await tellPhoneHowToReachLink() }
      }
      group.addTask {
        for await isConnected in link.connections() where isConnected {
          await tellPhoneHowToReachLink()
        }
      }
      group.addTask {
        for await _ in await settings.updates() { await tellPhoneHowToReachLink() }
      }
    }
  }

  private func tellPhoneHowToReachLink() async {
    await link.send(
      .reachable(direct: await directPath.endpoint, relay: await settings.settings.relayAddress)
    )
  }

  private func showSessionsOnPhone() async {
    for await summaries in await registry.updates() {
      await link.send(.sessions(summaries.fittingThePhoneLink))
    }
  }
}
