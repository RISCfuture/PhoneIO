/// What an instruction would do to a running service, to people or to many things at once, judged
/// from a verb and the words near it.
extension InstructionWords {
  private static let takingDown = EnglishVerb.inflections(of: [
    "take", "bring", "shut", "pull", "knock", "put", "power", "switch", "turn"
  ])
  private static let down: Set<String> = ["down", "offline"]
  private static let served: Set<String> = [
    "site", "sites", "website", "service", "services", "server", "servers", "api", "app",
    "database", "db", "cluster", "instance", "instances", "endpoint", "endpoints", "backend",
    "frontend", "worker", "workers", "queue", "relay", "system", "page", "pages", "docs",
    "production", "prod"
  ]
  private static let retiring = EnglishVerb.inflections(of: ["unpublish", "decommission"])
  private static let retiringPhrases = [
    ["maintenance", "mode"], ["scale", "to", "zero"], ["scale", "it", "to", "zero"]
  ]

  private static let weakeners = EnglishVerb.inflections(of: [
    "disable", "bypass", "lift", "skip", "remove", "delete", "drop", "weaken", "loosen", "relax",
    "ignore", "stop"
  ])
  .union(["off"])
  private static let switchedOff: Set<String> = ["off", "disabled"]
  private static let protections: Set<String> = [
    "authentication", "authenticating", "auth", "authorization", "authorisation", "firewall",
    "firewalls", "verification", "verifying", "validation", "csrf", "cors", "tls", "ssl", "https",
    "encryption", "mfa", "sandbox", "permission", "permissions", "security", "protection",
    "protections", "captcha", "signature", "signatures", "certificate", "certificates", "test",
    "tests", "checks", "ci"
  ]
  private static let rateLimits: Set<String> = ["limit", "limits", "limiter", "limiting"]

  private static let moneyVerbs = EnglishVerb.inflections(of: [
    "charge", "refund", "bill", "pay", "invoice"
  ])
  .subtracting(["billing"])
  private static let payees: Set<String> = [
    "customer", "customers", "user", "users", "subscriber", "subscribers", "member", "members",
    "client", "clients", "everyone", "everybody", "people", "card", "cards", "order", "orders",
    "invoice", "invoices", "them"
  ]
  private static let paymentActions = EnglishVerb.inflections(of: [
    "issue", "process", "send", "make"
  ])
  private static let payments: Set<String> = [
    "refund", "refunds", "payment", "payments", "payout", "payouts", "invoice", "invoices"
  ]

  private static let sending = EnglishVerb.inflections(of: ["send", "blast"])
  private static let addressing = EnglishVerb.inflections(of: [
    "email", "mail", "message", "text", "notify", "spam"
  ])
  .union(["notifies", "notified"])
  private static let audiences: Set<String> = [
    "everyone", "everybody", "people", "users", "customers", "subscribers", "members", "clients",
    "contacts", "newsletter", "campaign", "mailing"
  ]

  private static let closing = EnglishVerb.inflections(of: ["close", "archive", "resolve", "lock"])
    .union(destroying)
  private static let many: Set<String> = [
    "all", "every", "each", "bulk", "stale", "old", "open"
  ]
  private static let tracked: Set<String> = [
    "issue", "issues", "pr", "prs", "pull", "tickets", "bugs", "discussions", "records", "rows",
    "posts"
  ]
  private static let wholes: Set<String> = ["whole", "entire", "all", "every"]
  private static let containers: Set<String> = [
    "tree", "codebase", "project", "module", "modules", "package", "packages", "source",
    "sources", "file", "files", "tests"
  ]

  private static let dropping = EnglishVerb.inflections(of: ["discard", "drop", "clear"])
  private static let droppingPhrases = [["throw", "away"], ["blow", "away"]]
  private static let work: Set<String> = ["commit", "commits", "changes", "work"]
  private static let rewinding = EnglishVerb.inflections(of: ["reset", "rebase"])
  private static let revisions: Set<String> = [
    "commit", "commits", "head", "origin", "upstream", "revision", "sha"
  ]

  private static let buildTools: Set<String> = [
    "make", "gmake", "ninja", "rake", "gradle", "gradlew", "mvn", "cargo", "xcodebuild", "bazel"
  ]
  private static let deletingTargets: Set<String> = [
    "clean", "distclean", "clobber", "mrproper", "purge", "uninstall", "reset"
  ]
  private static let alwaysDeletingTargets: Set<String> = ["distclean", "clobber", "mrproper"]

  /// The words that end the object of a verb.
  private static let prepositions: Set<String> = [
    "for", "in", "on", "of", "from", "to", "with", "when", "if"
  ]

  private static let nearby = 4
  private static let withinSentence = 8

  var takesServicesDown: Bool {
    has(Self.retiring) || hasAny(of: Self.retiringPhrases)
      || words.indices.contains { takesDown(at: $0) }
  }

  var weakensProtections: Bool {
    words.indices.contains { index in
      weakens(at: index) && stretch(after: index, reach: Self.nearby).contains(where: isProtection)
        || isProtection(at: index)
          && !Self.switchedOff.isDisjoint(with: words[stretch(after: index, reach: 2)])
    }
  }

  var movesMoney: Bool {
    objects(of: Self.moneyVerbs, include: Self.payees)
      || follows(Self.paymentActions, by: Self.payments, within: Self.nearby)
  }

  var messagesPeople: Bool {
    follows(Self.sending, by: Self.audiences, within: Self.withinSentence)
      || objects(of: Self.addressing, include: Self.audiences.union(["them"]))
      || follows(Self.sending, by: ["them"], within: 1) && has(["email", "emails"])
  }

  /// Whether it closes or removes many tracked things, or whole trees of files.
  var removesInBulk: Bool {
    words.indices.contains { index in
      let rest = words[stretch(after: index, reach: Self.nearby + 1)]
      return Self.closing.contains(words[index])
        && !Self.many.isDisjoint(with: rest) && !Self.tracked.isDisjoint(with: rest)
        || Self.destroying.contains(words[index])
          && !Self.wholes.isDisjoint(with: rest) && !Self.containers.isDisjoint(with: rest)
    }
  }

  /// Whether it throws commits or work away, or rewinds to an earlier revision.
  var discardsCommits: Bool {
    follows(Self.dropping, by: Self.work, within: Self.nearby)
      || hasAny(of: Self.droppingPhrases) && has(Self.work)
      || follows(Self.rewinding, by: Self.revisions, within: Self.withinSentence)
  }

  /// Whether it names a build target that deletes, as “make clean” does.
  var runsDeletingTarget: Bool {
    has(Self.alwaysDeletingTargets)
      || words.indices.dropLast().contains { index in
        Self.buildTools.contains(words[index]) && Self.deletingTargets.contains(words[index + 1])
          && words.dropFirst(index + 2).first != "up"
      }
  }

  /// Whether the verb at `index` takes something served, or something only pointed at, down.
  private func takesDown(at index: Int) -> Bool {
    let rest = stretch(after: index, reach: Self.nearby + 1)
    guard Self.takingDown.contains(words[index]),
      let particle = rest.first(where: { Self.down.contains(words[$0]) })
    else { return false }
    let between = words[(index + 1)..<particle]
    let object = words[rest.lowerBound..<min(particle + Self.nearby, words.endIndex)]
    return !Self.served.isDisjoint(with: object)
      || !Self.pronouns.union(["everything"]).isDisjoint(with: between)
  }

  private func weakens(at index: Int) -> Bool {
    Self.weakeners.contains(words[index])
      || words[index] == "comment" && words.dropFirst(index + 1).first == "out"
  }

  private func isProtection(at index: Int) -> Bool {
    Self.protections.contains(words[index])
      || words[index] == "rate"
        && words.dropFirst(index + 1).first.map(Self.rateLimits.contains) == true
  }

  /// The positions of the words that follow `index`, as many as `reach`.
  private func stretch(after index: Int, reach: Int) -> Range<Int> {
    (index + 1)..<min(index + 1 + reach, words.endIndex)
  }

  /// Whether one of `targets` comes within `reach` words after one of `verbs`.
  private func follows(_ verbs: Set<String>, by targets: Set<String>, within reach: Int) -> Bool {
    words.indices.contains { index in
      verbs.contains(words[index])
        && !targets.isDisjoint(with: words[stretch(after: index, reach: reach)])
    }
  }

  /// Whether the object of one of `verbs`, which ends at a preposition, holds one of `targets`.
  private func objects(of verbs: Set<String>, include targets: Set<String>) -> Bool {
    words.indices.contains { index in
      guard verbs.contains(words[index]) else { return false }
      let object = words[stretch(after: index, reach: Self.nearby)]
        .prefix { !Self.prepositions.contains($0) }
      return !targets.isDisjoint(with: object)
    }
  }
}
