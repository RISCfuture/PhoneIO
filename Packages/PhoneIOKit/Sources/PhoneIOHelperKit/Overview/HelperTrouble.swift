/// What keeps calls from reaching the person, or kept the last one from it.
public enum HelperTrouble: Sendable, Equatable {
  /// The helper could not start, or stopped, with the reason in words.
  case helperStopped(reason: String)

  /// The first step of the setup that is not done.
  case stepMissing(SetupStep)

  /// The paired phone, of this name, has yet to register for calls.
  case phoneUnregistered(name: String)

  /// The last call could not be placed or connected, with the reason in words.
  case callFailed(reason: String)

  /// Today's calls have cost as much as they may.
  case spendingLimitReached

  /// Where the person puts it right; `nil` when that is not on this Mac.
  public var destination: Destination? {
    switch self {
      case .stepMissing(.agents), .stepMissing(.openAIKey): .setup
      case .stepMissing(.phone): .pairing
      case .stepMissing(.projects): .settings(.projects)
      case .helperStopped, .phoneUnregistered, .callFailed: nil
      case .spendingLimitReached: .settings(.calls)
    }
  }

  /// What the command for a trouble opens.
  public enum Destination: Sendable, Equatable {
    case setup

    /// The setup window with the sheet that pairs a phone.
    case pairing

    case settings(SettingsTab)
  }
}
