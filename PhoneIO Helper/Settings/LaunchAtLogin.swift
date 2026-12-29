import ServiceManagement

/// Registers the app to open when the person logs in.
protocol LoginItemRegistering {
  var status: LoginItemStatus { get }

  func setEnabled(_ isEnabled: Bool) throws
}

/// What the system will do with the app at login.
enum LoginItemStatus {
  case enabled
  case disabled

  /// The app is registered, but the person has to allow it in System Settings.
  case requiresApproval
}

/// The app’s login item, whose truth is the system’s: the person can change it in System Settings.
struct LaunchAtLogin: LoginItemRegistering {
  var status: LoginItemStatus {
    switch SMAppService.mainApp.status {
      case .enabled: .enabled
      case .requiresApproval: .requiresApproval
      case .notRegistered, .notFound: .disabled
      @unknown default: .disabled
    }
  }

  func setEnabled(_ isEnabled: Bool) throws {
    if isEnabled {
      try SMAppService.mainApp.register()
    } else {
      try SMAppService.mainApp.unregister()
    }
  }
}
