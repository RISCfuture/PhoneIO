import Foundation

/// The confines of one project folder: which paths are inside it, and which of those may be read.
struct ProjectFolder: Sendable {
  static let maxFileBytes = 1_048_576
  private static let privateDirectories: Set<String> = [".git", ".ssh"]
  private static let secretNames: Set<String> = [".env", ".netrc", "credentials.json", "master.key"]
  private static let secretPrefixes = [".env.", "id_rsa", "id_ed25519"]
  private static let secretSuffixes = [".p8", ".p12", ".pem", ".key", ".mobileprovision"]
  private static let templateNames: Set<String> = [".env.example", ".env.template"]

  /// Globs for the entries a search skips.
  static var secretGlobs: [String] {
    privateDirectories.sorted() + secretNames.sorted() + secretPrefixes.map { "\($0)*" }
      + secretSuffixes.map { "*\($0)" }
  }

  let root: URL

  init(root: URL) {
    self.root = root.resolvingSymlinksInPath()
  }

  private static func isSecret(_ components: [String]) -> Bool {
    let names = components.map { $0.lowercased() }
    guard let name = names.last else { return false }
    if names.contains(where: privateDirectories.contains) { return true }
    if templateNames.contains(name) { return false }
    return secretNames.contains(name) || secretPrefixes.contains(where: name.hasPrefix)
      || secretSuffixes.contains(where: name.hasSuffix)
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
