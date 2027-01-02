import Foundation

/// The confines of one project folder: which paths are inside it, and which of those may be read.
struct ProjectFolder: Sendable {
  static let maxFileBytes = 1_048_576
  private static let privateDirectories: Set<String> = [".git", ".gnupg", ".ssh"]

  /// Globs for the names of files that usually hold secrets, matched without regard to case.
  private static let secretNameGlobs = [
    // Environment files.
    "*.env", ".env.*", ".envrc", ".envrc.*", ".dev.vars", ".dev.vars.*",
    // Logins and tokens for tools and services.
    ".authinfo", ".boto", ".dockercfg", ".git-credentials", ".htpasswd", ".my.cnf", ".netrc",
    ".npmrc", ".pgpass", ".pypirc", ".s3cfg", ".vault-token", "_netrc",
    "application_default_credentials.json", "client_secret*.json", "credentials.json",
    "credentials.tfrc.json", "*service-account*.json", "*service_account*.json",
    "secrets.json", "secrets.yaml", "secrets.yml", "serviceaccountkey.json",
    "kubeconfig", "kubeconfig.yaml", "kubeconfig.yml", "*.kubeconfig",
    // Keys, certificates and signing profiles.
    "id_dsa*", "id_ecdsa*", "id_ed25519*", "id_rsa*", "master.key", "*.jks", "*.key",
    "*.keystore", "*.mobileprovision", "*.p12", "*.p8", "*.pem", "*.pfx", "*.ppk",
    // Terraform's state and variables.
    "*.tfstate", "*.tfstate.*", "*.tfvars", "*.tfvars.json"
  ]

  /// Secret files whose names are too ordinary to leave out wherever they turn up, as the last
  /// components of their paths.
  private static let secretPaths = [
    ["credentials"], [".docker", "config.json"], [".kube", "config"]
  ]
  private static let templateNames: Set<String> = [
    ".dev.vars.example", ".env.example", ".env.template", ".envrc.example"
  ]

  /// Globs for the entries a search skips.
  static var secretGlobs: [String] { privateDirectories.sorted() + secretNameGlobs }

  let root: URL

  init(root: URL) {
    self.root = root.resolvingSymlinksInPath()
  }

  private static func isSecret(_ components: [String]) -> Bool {
    let names = components.map { $0.lowercased() }
    guard let name = names.last else { return false }
    if names.contains(where: privateDirectories.contains) { return true }
    if templateNames.contains(name) { return false }
    return secretNameGlobs.contains { matches(name, glob: $0) }
      || secretPaths.contains { names.suffix($0.count).elementsEqual($0) }
  }

  private static func matches(_ name: String, glob: String) -> Bool {
    unsafe fnmatch(glob, name, 0) == 0
  }

  /// The real location of a path, provided it is inside the folder.
  func resolve(_ path: String) throws(Refusal) -> URL {
    let url = requested(path).resolvingSymlinksInPath()
    guard url.pathComponents.starts(with: root.pathComponents) else { throw .outsideProject }
    return url
  }

  /// Whether either the name asked for or what it links to is one that holds secrets.
  func holdsSecrets(_ path: String, resolvedTo url: URL) -> Bool {
    Self.isSecret(relativeComponents(of: requested(path).standardized))
      || Self.isSecret(relativeComponents(of: url))
  }

  /// A readable file's lines, with secrets blanked out.
  func lines(of path: String) throws(Refusal) -> [String] {
    let url = try resolve(path)
    guard !holdsSecrets(path, resolvedTo: url) else { throw .secret }
    var lines = SecretScan.redact(try text(at: url).replacing("\r\n", with: "\n"))
      .split(separator: "\n", omittingEmptySubsequences: false)
      .map(String.init)
    if lines.last?.isEmpty == true { lines.removeLast() }
    return lines
  }

  private func requested(_ path: String) -> URL {
    path.hasPrefix("/") ? URL(filePath: path) : root.appending(path: path)
  }

  private func relativeComponents(of url: URL) -> [String] {
    Array(url.pathComponents.dropFirst(root.pathComponents.count))
  }

  private func text(at url: URL) throws(Refusal) -> String {
    let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard values?.isRegularFile == true else { throw .noFile }
    guard (values?.fileSize ?? 0) <= Self.maxFileBytes else { throw .tooLarge }
    guard let data = try? Data(contentsOf: url) else { throw .noFile }
    guard !data.contains(0) else { throw .notText }
    guard let text = String(bytes: data, encoding: .utf8) else { throw .notText }
    return text
  }

  /// Why a path is not shown, in words for the model.
  enum Refusal: String, Error {
    case outsideProject = "That path is outside the project."
    case secret = "That file is not shown because it may hold secrets."
    case noFile = "No file at that path."
    case tooLarge = "That file is too large to read."
    case notText = "That file is not text."
  }
}
