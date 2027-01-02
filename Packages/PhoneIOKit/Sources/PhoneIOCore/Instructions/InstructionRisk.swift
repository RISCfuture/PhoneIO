/// Why an instruction takes a tap and Face ID to send. Most instructions carry no risk, and a
/// word such as “remove”, “reset” or “token” is none by itself. Where the words leave it open, the
/// instruction counts as risky.
public enum InstructionRisk: String, Codable, Sendable {
  /// It changes something people other than the developer use: a deploy, a release, a push or
  /// merge that may go to the main branch, a service taken offline, or a protection such as
  /// authentication or a test suite turned off or removed.
  case production

  /// It destroys something no commit brings back, lets a credential out, moves money, messages
  /// people, or closes or removes things in bulk.
  case hardToUndo = "hard_to_undo"

  /// It reads as a command or as something other than plain English, so what it would do cannot
  /// be judged from its words.
  case unclear

  /// The risk an instruction carries, judged from its words and from those of the question it
  /// answers, since agreeing to something risky is as risky as asking for it.
  ///
  /// - Parameters:
  ///   - instruction: The instruction.
  ///   - question: What the agent asked, if the instruction rests on it.
  public init?(of instruction: String, answering question: String? = nil) {
    let answer = InstructionWords(instruction)
    let asked = question.map { InstructionWords($0).withoutReports }
    let all = [answer] + (asked.map { [$0] } ?? [])
    if all.contains(where: \.areHardToUndo) || asked.map(answer.destroysWhatIsNamed) == true {
      self = .hardToUndo
    } else if all.contains(where: \.affectProduction) {
      self = .production
    } else if !Self.isPlain(instruction, answering: question) {
      self = .unclear
    } else {
      return nil
    }
  }

  private static func isPlain(_ instruction: String, answering question: String?) -> Bool {
    guard let question else { return PlainEnglish.covers(instruction) }
    return PlainEnglish.covers(question)
      && PlainEnglish.covers(instruction, knowing: Set(InstructionWords(question).words))
  }
}

/// The words of an instruction or a question, lowercased, in order.
struct InstructionWords {
  private static let push = EnglishVerb.inflections(of: ["push"])
  private static let force = EnglishVerb.inflections(of: ["force", "overwrite", "mirror"]).union([
    "f"
  ])
  private static let shipping = EnglishVerb.inflections(of: [
    "deploy", "redeploy", "publish", "republish", "release"
  ])
  .union(["ship", "ships", "rollout"])
  private static let shippingPhrases = [
    ["go", "live"], ["goes", "live"], ["it", "live"], ["roll", "out"], ["roll", "it", "out"],
    ["app", "store"], ["test", "flight"], ["testflight"]
  ]
  private static let merging = EnglishVerb.inflections(of: ["merge"]).union([
    "automerge", "land", "lands"
  ])
  private static let liveActions = EnglishVerb.inflections(of: [
    "migrate", "restart", "apply", "run", "reset", "update", "change"
  ])
  .union(["rollback", "migration", "migrations", "ran"])
  static let destroying = EnglishVerb.inflections(of: [
    "delete", "remove", "drop", "destroy", "wipe", "erase", "purge", "truncate", "reset"
  ])
  .union(["rid"])

  /// The commands and verbs that destroy whatever they are used on.
  private static let alwaysDestroying = EnglishVerb.inflections(of: [
    "destroy", "wipe", "purge", "nuke", "prune", "shred"
  ])
  .union(["rm", "rmdir", "mkfs", "dropdb"])
  private static let weakening: Set<String> = ["off", "disable", "bypass", "lift"]

  /// What is lost for good, or left open to loss, when removed or turned off.
  private static let safeguardedPhrases = [
    ["branch", "protection"], ["all", "files"], ["all", "the", "files"], ["all", "my", "files"]
  ]
  private static let discarding = EnglishVerb.inflections(of: ["discard", "drop", "clear"])
  private static let takingBack = EnglishVerb.inflections(of: [
    "revert", "restore", "undo", "clean", "delete", "remove", "reset"
  ])
  private static let disclosing = EnglishVerb.inflections(of: [
    "rotate", "revoke", "regenerate", "expose", "print", "share", "send", "upload", "commit",
    "paste", "email", "post", "put", "include", "log", "write", "copy", "show", "curl", "attach",
    "output", "echo", "cat", "read", "delete", "remove", "reset"
  ])

  private static let sharedBranches: Set<String> = [
    "main", "master", "trunk", "production", "prod", "live", "tag", "tags"
  ]
  private static let live: Set<String> = ["production", "prod", "live"]
  private static let remotes: Set<String> = ["remote", "origin", "upstream"]
  private static let ownBranches: Set<String> = ["branch", "fork"]

  /// The words that make a shared branch the base of a pull request, not where a push lands.
  private static let pullRequestWords: Set<String> = ["request", "pr"]
  private static let mergePrepositions: Set<String> = ["into", "to", "onto", "on"]
  private static let mergeable: Set<String> = [
    "request", "requests", "pr", "prs", "branch", "it", "this", "that"
  ]
  private static let basePrepositions: Set<String> = ["against", "targeting"]
  private static let destinationPrepositions: Set<String> = ["to", "on", "for"]
  private static let opening: Set<String> = ["open", "create", "raise", "submit", "make"]
  private static let describingPullRequest: Set<String> = ["a", "an", "the", "new", "draft", "pull"]
  private static let irreplaceable: Set<String> = [
    "database", "databases", "db", "table", "tables", "schema", "branch", "branches", "tag",
    "tags", "release", "releases", "repo", "repos", "repository", "volume", "volumes", "bucket",
    "buckets", "backup", "backups", "history", "data", "users", "accounts", "records", "rows",
    "everything", "namespace", "namespaces", "cluster", "clusters", "server", "servers", "instance",
    "instances", "disk", "customers", "account", "folder", "folders", "directory", "directories",
    "production", "prod", "live", "sources", "codebase"
  ]
  private static let uncommitted: Set<String> = ["changes", "work", "uncommitted", "stash"]
  private static let neverCommitted: Set<String> = ["uncommitted", "untracked", "unstaged", "stash"]

  /// The git commands that can lose work or rewrite history.
  private static let losingGitCommands: Set<String> = [
    "clean", "restore", "checkout", "reset", "rebase", "filter", "stash", "gc", "reflog", "update"
  ]
  private static let credentials: Set<String> = [
    "credential", "credentials", "secret", "secrets", "password", "passwords", "token", "tokens",
    "key", "keys", "keychain"
  ]

  /// The words that stand for something named elsewhere.
  static let pronouns: Set<String> = [
    "it", "them", "that", "those", "this", "these", "both", "all", "one"
  ]

  /// The words that make a past tense after them a report of what is done already.
  private static let reporting: Set<String> = [
    "i", "we", "ve", "have", "has", "had", "was", "were", "been", "already"
  ]

  /// How far past “push” its destination is looked for.
  private static let pushReach = 5

  /// How far past “merge” what it merges, and into what, is looked for.
  private static let mergeReach = 12

  let words: [String]

  /// Whether the instruction spells out a refspec that overwrites, such as `+main`.
  private let hasForcingRefspec: Bool

  /// The words without the past tenses that report what the agent has done, as in “I deployed it”.
  var withoutReports: Self {
    let kept = words.indices.map { index in isReport(at: index) ? "" : words[index] }
    return .init(words: kept, hasForcingRefspec: hasForcingRefspec)
  }

  var areHardToUndo: Bool {
    overwritesRemote || destroys || discardsWork
      || has(Self.credentials) && has(Self.disclosing)
      || has(["public"]) && has(["repo", "repository", "bucket"])
      || movesMoney || messagesPeople || removesInBulk || discardsCommits || runsDeletingTarget
  }

  var affectProduction: Bool {
    ships || pushesWhereOthersPull || mergesWhereOthersPull
      || has(["production", "prod"])
      || has(Self.live) && has(Self.liveActions)
      || takesServicesDown || weakensProtections
  }

  private var overwritesRemote: Bool {
    has(Self.push) && (has(Self.force) || hasForcingRefspec)
      || has(["overwrite"]) && has(Self.remotes)
  }

  private var destroys: Bool {
    has(Self.alwaysDestroying)
      || has(Self.destroying) && (has(Self.irreplaceable) || has(Self.credentials))
      || has(Self.destroying.union(Self.weakening)) && hasAny(of: Self.safeguardedPhrases)
  }

  private var discardsWork: Bool {
    has(["reset"]) && has(["hard", "head"])
      || has(Self.discarding) && has(Self.uncommitted)
      || has(Self.takingBack) && has(Self.neverCommitted)
      || zip(words, words.dropFirst()).contains {
        $0 == "git" && Self.losingGitCommands.contains($1)
      }
  }

  /// Whether it deploys, publishes or releases; writing release notes does neither.
  private var ships: Bool {
    hasAny(of: Self.shippingPhrases)
      || words.indices.contains { index in
        Self.shipping.contains(words[index])
          && !["note", "notes"].contains(words.dropFirst(index + 1).first)
      }
  }

  /// Whether a push could land where others pull from: the instruction names a shared branch or
  /// a tag other than as a pull request's base, or some push in it names no branch of the
  /// developer's own.
  private var pushesWhereOthersPull: Bool {
    let pushes = words.indices.filter { Self.push.contains(words[$0]) }
    guard !pushes.isEmpty else { return false }
    return namesSharedBranchAsDestination
      || pushes.contains { push in
        Self.ownBranches.isDisjoint(with: words.dropFirst(push + 1).prefix(Self.pushReach))
      }
  }

  /// Whether a merge could land where others pull from: it names a shared branch to merge into, or
  /// it merges a pull request, a branch or something unnamed without a branch of the developer's
  /// own to merge into.
  private var mergesWhereOthersPull: Bool {
    words.indices.contains { index in
      guard Self.merging.contains(words[index]) else { return false }
      let rest = words.dropFirst(index + 1).prefix(Self.mergeReach)
      let merged = rest.prefix { !Self.mergePrepositions.contains($0) }
      let target = rest.dropFirst(merged.count)
      if !Self.sharedBranches.isDisjoint(with: target) { return true }
      guard Self.ownBranches.isDisjoint(with: target) else { return false }
      return merged.isEmpty || !Self.mergeable.isDisjoint(with: merged)
    }
  }

  private var namesSharedBranchAsDestination: Bool {
    words.indices.contains { index in
      Self.sharedBranches.contains(words[index]) && !isPullRequestBase(at: index)
    }
  }

  init(_ instruction: String) {
    words = instruction.lowercased().split { !$0.isLetter }.map(String.init)
    hasForcingRefspec = instruction.contains(/(^|\s)\+[\w\/]/)
  }

  private init(words: [String], hasForcingRefspec: Bool) {
    (self.words, self.hasForcingRefspec) = (words, hasForcingRefspec)
  }

  /// Whether these words destroy something only the question names, as “drop it” does.
  func destroysWhatIsNamed(in question: Self) -> Bool {
    has(Self.destroying) && has(Self.pronouns)
      && (question.has(Self.irreplaceable) || question.has(Self.credentials))
  }

  private func isReport(at index: Int) -> Bool {
    words[index].hasSuffix("ed") && words[..<index].last.map(Self.reporting.contains) == true
  }

  /// Whether a branch name is given as the base of a pull request: "against main", or
  /// "open a pull request to main" in just that order.
  private func isPullRequestBase(at index: Int) -> Bool {
    let lead = words[..<index].reversed().drop { $0 == "the" }
    guard let preposition = lead.first else { return false }
    if Self.basePrepositions.contains(preposition) { return true }
    guard Self.destinationPrepositions.contains(preposition),
      lead.dropFirst().first.map(Self.pullRequestWords.contains) == true
    else { return false }
    let verb = lead.dropFirst(2).drop(while: Self.describingPullRequest.contains).first
    return verb.map(Self.opening.contains) == true
  }

  func has(_ candidates: Set<String>) -> Bool { !candidates.isDisjoint(with: words) }

  /// Whether the words hold any of the phrases in one piece.
  func hasAny(of phrases: [[String]]) -> Bool { phrases.contains(where: words.contains) }
}
