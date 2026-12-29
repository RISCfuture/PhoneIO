import Foundation

/// What launched the app: a normal run, Xcode rendering previews, or a UI test.
nonisolated enum LaunchEnvironment {
  private static let testingArgument = "-uiTesting"
  private static let testDefaultsName = "codes.tim.PhoneIO.Helper.UITests"

  /// Whether a debug build was launched with the `-uiTesting` argument.
  static let isUITesting: Bool = {
    #if DEBUG
      ProcessInfo.processInfo.arguments.contains(testingArgument)
    #else
      false
    #endif
  }()

  /// Whether Xcode launched a debug build to render previews, which show no window of the app's own.
  static let isRunningForPreviews: Bool = {
    #if DEBUG
      ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1"
    #else
      false
    #endif
  }()

  /// Whether the app must keep to itself: a home folder of its own, no Keychain, no network, no
  /// login item and no notifications.
  static var isIsolated: Bool { isUITesting || isRunningForPreviews }

  /// Where the app keeps its preferences; an isolated launch starts from an empty store of its own.
  @MainActor static let defaults: UserDefaults = {
    guard isIsolated, let defaults = UserDefaults(suiteName: testDefaultsName) else {
      return .standard
    }
    defaults.removePersistentDomain(forName: testDefaultsName)
    return defaults
  }()
}
