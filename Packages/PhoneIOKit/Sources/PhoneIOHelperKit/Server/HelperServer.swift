public import Foundation
import HTTPTypes
import Hummingbird
import PhoneIOCore

/// Serves the helper's API on its Unix socket to the mod, the Codex hooks and the CLI.
struct HelperServer: Sendable {
  private let services: HelperServices

  private var registry: SessionRegistry { services.registry }
  private var paths: HelperPaths { services.paths }

  init(services: HelperServices) {
    self.services = services
  }

  /// Runs until the task is cancelled.
  ///
  /// - Throws: ``HelperServerError/alreadyRunning`` when another helper answers on the socket.
  func run() async throws {
    try await claimSocket()
    let application = Application(
      router: router(),
      configuration: .init(address: .unixDomainSocket(path: paths.socket.path))
    )
    try await application.run()
  }

  private func claimSocket() async throws {
    guard FileManager.default.fileExists(atPath: paths.socket.path) else { return }
    if await HelperClient(paths: paths).isHelperRunning { throw HelperServerError.alreadyRunning }
    try FileManager.default.removeItem(at: paths.socket)
  }

  private func router() -> Router<BasicRequestContext> {
    let router = Router()
    addClientRoutes(to: router)
    addClaudeRoutes(to: router)
    addCodexRoutes(to: router)
    addSetupRoutes(to: router)
    addCallRoutes(to: router)
    return router
  }
}

// MARK: - Routes

extension HelperServer {
  private static let loopParameter: Substring = "loop"

  private func addClientRoutes(to router: Router<BasicRequestContext>) {
    router.get("sessions") { request, context in
      try await context.responseEncoder.encode(registry.summaries, from: request, context: context)
    }
    router.post("sessions/reply") { request, context in
      let reply = try await request.decode(as: ReplyRequest.self, context: context)
      let result = await registry.reply(to: reply)
      return try context.responseEncoder.encode(result, from: request, context: context)
    }
  }

  private func addClaudeRoutes(to router: Router<BasicRequestContext>) {
    router.post("claude/events") { request, context -> HTTPResponse.Status in
      let event = try await request.decode(as: ClaudeEvent.self, context: context)
      await registry.record(
        event.sessionEvents(at: .now),
        for: event.key,
        workingDirectory: event.workingDirectory
      )
      return .noContent
    }
    router.get("claude/sessions/:session/command") { request, context -> Response in
      let session = try context.parameters.require("session")
      let loop = request.uri.queryParameters[Self.loopParameter].map(String.init) ?? ""
      switch await registry.nextCommand(forClaudeSession: session, loop: loop) {
        case .command(let command):
          return try context.responseEncoder.encode(command, from: request, context: context)
        case .superseded:
          return Response(status: .gone)
      }
    }
    router.post("claude/commands/:command/outcome") { request, context -> HTTPResponse.Status in
      let command = try context.parameters.require("command", as: UUID.self)
      let outcome = try await request.decode(as: CommandOutcome.self, context: context)
      await registry.finishCommand(command, outcome: outcome)
      return .noContent
    }
  }

  private func addCodexRoutes(to router: Router<BasicRequestContext>) {
    router.post("codex/hooks") { request, context -> HTTPResponse.Status in
      let hook = try await request.decode(as: CodexHookEvent.self, context: context)
      await registry.record(
        hook.sessionEvents(at: .now),
        for: hook.key,
        workingDirectory: hook.workingDirectory
      )
      return .noContent
    }
  }
}

// MARK: - Setup and calls

extension HelperServer {
  private func addSetupRoutes(to router: Router<BasicRequestContext>) {
    router.get("setup") { request, context in
      try await context.responseEncoder.encode(setupStatus(), from: request, context: context)
    }
    router.put("secrets/:secret") { request, context -> HTTPResponse.Status in
      let secret = try context.parameters.require("secret", as: Secret.self)
      let body = try await request.decode(as: SecretValue.self, context: context)
      try services.secrets.write(body.value, for: secret)
      return .noContent
    }
    router.put("settings/push") { request, context -> HTTPResponse.Status in
      let push = try await request.decode(as: PushConfiguration.self, context: context)
      try await services.settings.update { $0.push = push }
      await services.calls.askForLeaveToRingIfNeeded()
      return .noContent
    }
    router.put("settings/relay") { request, context -> HTTPResponse.Status in
      let choice = try await request.decode(as: RelayChoice.self, context: context)
      try await services.settings.update { $0.ring(through: choice) }
      await services.calls.askForLeaveToRingIfNeeded()
      return .noContent
    }
    router.post("pairing") { request, context in
      let pairing = try await request.decode(as: PairingRequest.self, context: context)
      let endpoint: URL? =
        if let endpoint = pairing.endpoint { endpoint } else { await services.directPath.refresh() }
      let invitation = try Pairing(secrets: services.secrets).invitation(
        endpoint: endpoint,
        relay: await services.settings.settings.relayAddress
      )
      return try context.responseEncoder.encode(invitation, from: request, context: context)
    }
  }

  private func addCallRoutes(to router: Router<BasicRequestContext>) {
    router.delete("pairing") { _, _ -> HTTPResponse.Status in
      try Pairing(secrets: services.secrets).revoke()
      try await services.settings.update { $0.forgetHandsets() }
      await services.link.dropPhone()
      // The answer does not wait for Tailscale, and a failure to withdraw is logged.
      Task { try? await services.directPath.withdraw() }
      return .noContent
    }
    router.delete("direct-path") { _, _ -> HTTPResponse.Status in
      try await services.directPath.withdraw()
      return .noContent
    }
    router.get("presence") { request, context in
      try await context.responseEncoder.encode(
        services.away.status(),
        from: request,
        context: context
      )
    }
    router.put("presence") { request, context in
      let declaration = try await request.decode(as: PresenceDeclaration.self, context: context)
      await services.away.setLeaving(declaration.isLeaving)
      return try await context.responseEncoder.encode(
        PresenceAnswer(message: answer(to: declaration)),
        from: request,
        context: context
      )
    }
    router.get("projects") { request, context in
      try await context.responseEncoder.encode(
        services.settings.settings.projects,
        from: request,
        context: context
      )
    }
    router.put("projects") { request, context in
      let change = try await request.decode(as: ProjectChange.self, context: context)
      if change.isShared, FolderToShare(change.folder).breadth == .refused {
        throw HTTPError(.forbidden)
      }
      let settings = try await services.settings.update {
        $0.setProject(change.folder, isShared: change.isShared)
      }
      return try context.responseEncoder.encode(settings.projects, from: request, context: context)
    }
    router.post("calls") { request, context in
      let call = try await request.decode(as: CallRequest.self, context: context)
      return try await context.responseEncoder.encode(
        placeCall(about: call.subject),
        from: request,
        context: context
      )
    }
    router.post("rehearsals") { request, context in
      let rehearsal = try await request.decode(as: RehearsalRequest.self, context: context)
      return try await context.responseEncoder.encode(
        rehearse(rehearsal),
        from: request,
        context: context
      )
    }
    router.get("spending") { request, context in
      try await context.responseEncoder.encode(
        services.calls.spending(),
        from: request,
        context: context
      )
    }
    router.get("calls/latest") { request, context in
      try await context.responseEncoder.encode(
        services.calls.latestRecord,
        from: request,
        context: context
      )
    }
  }

  private func setupStatus() async throws -> SetupStatus {
    let settings = await services.settings.settings
    return SetupStatus(
      storedSecrets: Set(try Secret.allCases.filter { try services.secrets.read($0) != nil }),
      push: settings.push,
      relay: settings.relay,
      canRingPhone: settings.canRingPhone,
      phone: settings.phone,
      isPhoneConnected: await services.link.isConnected,
      phoneLinkPort: settings.phoneLinkPort,
      directPath: await services.directPath.endpoint
    )
  }

  private func answer(to declaration: PresenceDeclaration) async -> String {
    guard declaration.isLeaving else {
      return String(
        localized:
          "Welcome back. PhoneIO rings only once you’ve been away from the Mac for a while.",
        bundle: .module
      )
    }
    let settings = await services.settings.settings
    if settings.phone?.takesCalls != true {
      return String(
        localized: "PhoneIO can’t ring yet: no phone is paired. Run “phoneio pair”.",
        bundle: .module
      )
    }
    if !settings.canRingPhone {
      return String(
        localized:
          "PhoneIO can’t ring yet: the phone hasn’t registered for calls. Open PhoneIO on the iPhone.",
        bundle: .module
      )
    }
    return String(
      localized: """
        PhoneIO will ring your phone when a session in a shared project is ready for you. Run \
        /call-me off, or “phoneio back”, when you return.
        """,
      bundle: .module
    )
  }

  private func rehearse(_ rehearsal: RehearsalRequest) async -> CallPlacement {
    do {
      return .ringing(
        try await services.calls.rehearse(
          about: rehearsal.subject,
          lines: rehearsal.lines,
          isPhoneLocked: rehearsal.isPhoneLocked
        )
      )
    } catch {
      return .failed(error.explanation)
    }
  }

  private func placeCall(about subject: SessionKey?) async -> CallPlacement {
    do {
      return .ringing(try await services.calls.ring(about: subject))
    } catch {
      return .failed(error.explanation)
    }
  }
}

/// Why the helper's server could not start.
public enum HelperServerError: LocalizedError {
  case alreadyRunning

  public var errorDescription: String? {
    String(localized: "Couldn’t start the PhoneIO helper.", bundle: .module)
  }

  public var failureReason: String? {
    switch self {
      case .alreadyRunning:
        String(localized: "Another PhoneIO helper is already running.", bundle: .module)
    }
  }
}
