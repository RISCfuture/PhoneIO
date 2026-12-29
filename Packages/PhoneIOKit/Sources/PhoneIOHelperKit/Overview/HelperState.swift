/// Everything that decides what the menu bar item and the top of the panel show.
public struct HelperState: Sendable, Equatable {
  public var call: CallPhase

  /// Why the helper is not running, in words; `nil` while it runs.
  public var stopReason: String?

  /// How far the setup has come; `nil` until it is checked.
  public var setup: SetupProgress?

  public var phone: PhoneStanding
  public var quietHours: QuietHours?
  public var isNotToBeDisturbed: Bool

  /// The hour of the day, from 0 to 23.
  public var hour: Int

  public var isMicrophoneInUse: Bool

  /// Whether the person said they were leaving the Mac.
  public var isLeaving: Bool

  /// What calls have cost today; `nil` until that is known.
  public var spending: SpendingSummary?

  /// How many sessions wait for the person.
  public var waitingSessions: Int

  public init(
    call: CallPhase = .idle,
    stopReason: String? = nil,
    setup: SetupProgress? = nil,
    phone: PhoneStanding = .unpaired,
    quietHours: QuietHours? = nil,
    isNotToBeDisturbed: Bool = false,
    hour: Int = 12,
    isMicrophoneInUse: Bool = false,
    isLeaving: Bool = false,
    spending: SpendingSummary? = nil,
    waitingSessions: Int = 0
  ) {
    self.call = call
    self.stopReason = stopReason
    self.setup = setup
    self.phone = phone
    self.quietHours = quietHours
    self.isNotToBeDisturbed = isNotToBeDisturbed
    self.hour = hour
    self.isMicrophoneInUse = isMicrophoneInUse
    self.isLeaving = isLeaving
    self.spending = spending
    self.waitingSessions = waitingSessions
  }
}
