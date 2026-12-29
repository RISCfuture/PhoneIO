import LocalAuthentication

/// How the phone checks that it is its owner who is sending an instruction.
enum AuthenticationMethod {
  case faceID
  case touchID
  case passcode

  /// The method this phone is set up for.
  static var current: Self {
    let context = LAContext()
    let biometrics = LAPolicy.deviceOwnerAuthenticationWithBiometrics
    guard unsafe context.canEvaluatePolicy(biometrics, error: nil) else { return .passcode }
    return switch context.biometryType {
      case .faceID: .faceID
      case .touchID: .touchID
      default: .passcode
    }
  }

  /// The SF Symbol that stands for the method.
  var symbolName: String {
    switch self {
      case .faceID: "faceid"
      case .touchID: "touchid"
      case .passcode: "lock"
    }
  }
}
