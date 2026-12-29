import SystemConfiguration

/// The Mac's name as System Settings shows it.
public enum MacName {
  /// The name now, or “Mac” when the system gives none.
  public static var current: String {
    SCDynamicStoreCopyComputerName(nil, nil) as String? ?? "Mac"
  }
}
