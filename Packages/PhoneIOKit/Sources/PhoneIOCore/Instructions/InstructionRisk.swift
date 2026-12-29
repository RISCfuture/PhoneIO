/// Why an instruction takes a tap and Face ID to send. Most instructions carry no risk, and a
/// word such as “remove”, “reset” or “token” is none by itself.
public enum InstructionRisk: String, Codable, Sendable {
  /// It changes something people other than the developer use: a deploy, a release, or a push
  /// that may go to the main branch.
  case production

  /// It destroys something no commit brings back, or lets a credential out.
  case hardToUndo = "hard_to_undo"

  /// The risk an instruction carries, judged from its words.
  public init?(of instruction: String) {
    let words = Words(instruction)
    if words.areHardToUndo {
      self = .hardToUndo
    } else if words.affectProduction {
      self = .production
    } else {
      return nil
    }
  }
}

/// An instruction's words, lowercased, in order.
private struct Words {
  private static let push = inflections(of: ["push"])
  private static let force = inflections(of: ["force", "overwrite", "mirror"]).union(["f"])
  private static let shipping = inflections(of: ["deploy", "publish", "release"])
  private static let liveActions = inflections(of: [
    "migrate", "restart", "apply", "run", "reset", "update", "change"
  ])
  .union(["rollback", "migration", "migrations", "ran"])
  private static let destroying = inflections(of: [
    "delete", "remove", "drop", "destroy", "wipe", "erase", "purge", "truncate", "reset"
  ])
  private static let discarding = inflections(of: ["discard", "drop", "clear"])
  private static let disclosing = inflections(of: [
    "rotate", "revoke", "regenerate", "expose", "print", "share", "send", "upload", "commit",
    "paste", "email", "post", "put", "include", "log", "write", "copy", "show", "curl", "attach",
    "output", "echo", "cat", "read", "delete", "remove", "reset"
  ])

  private static let sharedBranches: Set<String> = [
    "main", "master", "trunk", "production", "prod", "live", "tag", "tags"
  ]
  private static let live: Set<String> = ["production", "prod", "live"]
  private static let ownBranches: Set<String> = ["branch", "fork"]

  /// The words that make a shared branch the base of a pull request, not where a push lands.
  private static let pullRequestWords: Set<String> = ["request", "pr"]
  private static let basePrepositions: Set<String> = ["against", "targeting"]
  private static let destinationPrepositions: Set<String> = ["to", "on", "for"]
  private static let opening: Set<String> = ["open", "create", "raise", "submit", "make"]
  private static let describingPullRequest: Set<String> = ["a", "an", "the", "new", "draft", "pull"]
  private static let irreplaceable: Set<String> = [
    "database", "databases", "db", "table", "tables", "schema", "branch", "branches", "tag",
    "tags", "release", "releases", "repo", "repos", "repository", "volume", "volumes", "bucket",
    "buckets", "backup", "backups", "history", "data", "users", "accounts", "records", "rows",
    "everything", "folder", "folders", "directory", "directories", "production", "prod", "live"
  ]
  private static let uncommitted: Set<String> = ["changes", "work", "uncommitted", "stash"]
  private static let recursiveFlags: Set<String> = ["rf", "fr", "r"]
  private static let credentials: Set<String> = [
    "credential", "credentials", "secret", "secrets", "password", "passwords", "token", "tokens",
    "key", "keys", "keychain"
  ]

  /// How far past “push” its destination is looked for.
  private static let reach = 5

  private let words: [String]

  /// Whether the instruction spells out a refspec that overwrites, such as `+main`.
  private let hasForcingRefspec: Bool

  var areHardToUndo: Bool {
    has(Self.push) && (has(Self.force) || hasForcingRefspec)
      || has(["reset"]) && has(["hard"])
      || has(["rm"]) && has(Self.recursiveFlags)
      || has(Self.destroying) && (has(Self.irreplaceable) || has(Self.credentials))
      || has(Self.discarding) && has(Self.uncommitted)
      || has(Self.credentials) && has(Self.disclosing)
  }

  var affectProduction: Bool {
    ships || pushesWhereOthersPull || has(Self.live) && has(Self.liveActions)
  }

  /// Whether it deploys, publishes or releases; writing release notes does neither.
  private var ships: Bool {
    words.indices.contains { index in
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
        Self.ownBranches.isDisjoint(with: words.dropFirst(push + 1).prefix(Self.reach))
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

  private static func inflections(of verbs: [String]) -> Set<String> {
    Set(
      verbs.flatMap { verb in
        let stem = verb.hasSuffix("e") ? String(verb.dropLast()) : verb
        let doubled = verb + verb.suffix(1)
        return [
          verb, verb + "s", verb + "es", stem + "ed", stem + "ing", doubled + "ed", doubled + "ing"
        ]
      }
    )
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

  private func has(_ candidates: Set<String>) -> Bool { !candidates.isDisjoint(with: words) }
}
