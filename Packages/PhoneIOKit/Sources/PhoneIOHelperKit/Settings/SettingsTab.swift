/// The tabs of the helper's Settings window.
public enum SettingsTab: String, CaseIterable, Sendable {
  case general
  case projects

  /// When the Mac rings the phone.
  case ringing

  /// What happens on a call, what calls may cost and what places them.
  case calls

  case updates

  /// The preference that remembers the tab shown last.
  public static let storageKey = "settingsTab"

  /// The names of tabs that preferences may still hold from versions that had them.
  private static let retiredNames: [String: Self] = ["calling": .ringing]

  /// The tab of this name, or the one that took over from it.
  public init?(rawValue: String) {
    guard
      let tab = Self.allCases.first(where: { $0.rawValue == rawValue })
        ?? Self.retiredNames[rawValue]
    else { return nil }
    self = tab
  }
}
