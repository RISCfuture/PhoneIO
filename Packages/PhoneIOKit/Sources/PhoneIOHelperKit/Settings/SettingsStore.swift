import Foundation

/// Reads and writes the helper's settings file.
public actor SettingsStore {
  private let file: URL
  private let changes = Broadcast(HelperSettings())
  private var cached: HelperSettings? {
    didSet { if let cached { changes.send(cached) } }
  }

  /// The current settings; the defaults when the file is missing or unreadable.
  public var settings: HelperSettings {
    if let cached { return cached }
    let loaded = (try? Data(contentsOf: file)).flatMap {
      try? JSONDecoder().decode(HelperSettings.self, from: $0)
    }
    let settings = loaded ?? HelperSettings()
    cached = settings
    return settings
  }

  /// Creates a store for the settings file at the given paths.
  public init(paths: HelperPaths = .standard) {
    file = paths.settings
  }

  /// The settings as they stand now, and again each time one changes, whoever changed it.
  public func updates() -> AsyncStream<HelperSettings> {
    changes.send(settings)
    return changes.updates()
  }

  /// Applies a change and saves the result.
  @discardableResult
  public func update(_ change: @Sendable (inout HelperSettings) -> Void) throws -> HelperSettings {
    var settings = settings
    change(&settings)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(settings).write(to: file, options: .atomic)
    cached = settings
    return settings
  }
}
