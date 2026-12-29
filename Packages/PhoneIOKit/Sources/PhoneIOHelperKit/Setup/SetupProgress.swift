/// How many steps of the setup are done, and which one to take next.
public struct SetupProgress: Sendable, Equatable {
  public let finished: Set<SetupStep>

  /// The steps taken on this Mac that something elsewhere has yet to finish, as when a paired phone
  /// has still to register.
  public let underWay: Set<SetupStep>

  public var doneCount: Int { finished.count }

  public var stepCount: Int { SetupStep.allCases.count }

  /// The first step the person can take on this Mac; `nil` when there is none, though a step may
  /// still be under way.
  public var next: SetupStep? {
    SetupStep.allCases.first { !finished.contains($0) && !underWay.contains($0) }
  }

  /// Whether every step is done.
  public var isComplete: Bool { doneCount == stepCount }

  public init(finished: Set<SetupStep>, underWay: Set<SetupStep> = []) {
    self.finished = finished
    self.underWay = underWay.subtracting(finished)
  }
}
