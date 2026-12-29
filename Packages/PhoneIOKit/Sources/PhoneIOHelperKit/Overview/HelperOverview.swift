/// What the top of the panel says. The menu bar item's ``condition`` follows from the same lines, so
/// the two always agree.
public struct HelperOverview: Sendable, Equatable {
  /// The least a day's calls must cost to show as more than nothing, in US dollars.
  private static let leastSpendingShown = 0.005

  /// The call that is ringing or under way, if any.
  public let call: LiveCall?

  /// What most needs putting right, if anything.
  public let trouble: HelperTrouble?

  /// Whether the phone will ring; `nil` during a call, and while there is trouble or no telling.
  public let forecast: RingForecast?

  /// What calls have cost today, when that is anything to speak of.
  public let spending: SpendingSummary?

  private let waitingSessions: Int

  /// The state at a glance, as the menu bar item shows it.
  public var condition: HelperCondition {
    switch call {
      case .ringing: return .ringing
      case .underWay: return .onCall
      case nil: break
    }
    if let trouble { return .needsAttention(trouble) }
    return waitingSessions == 0 ? .idle : .waiting(sessions: waitingSessions)
  }

  public init(_ state: HelperState) {
    call = LiveCall(state.call)
    trouble = HelperTrouble(state)
    forecast = call == nil && trouble == nil ? RingForecast(state) : nil
    spending = state.spending.flatMap {
      $0.estimatedCostUSD < Self.leastSpendingShown ? nil : $0
    }
    waitingSessions = state.waitingSessions
  }

  /// A call going on now.
  public enum LiveCall: Sendable, Equatable {
    /// The phone is ringing.
    case ringing

    /// The call was answered and goes on.
    case underWay

    init?(_ phase: CallPhase) {
      switch phase {
        case .ringing: self = .ringing
        case .underWay: self = .underWay
        case .idle, .failed: return nil
      }
    }
  }
}

/// The helper's state at a glance, as the menu bar item shows it.
public enum HelperCondition: Sendable, Equatable {
  case ringing
  case onCall

  /// Calls don't reach the person until something is put right.
  case needsAttention(HelperTrouble)

  case waiting(sessions: Int)
  case idle
}

/// Whether a session that needs the person will ring the phone, and what decides it.
public enum RingForecast: Sendable, Equatable {
  /// The phone rings once the person has been away for a while.
  case whenAway(phone: String)

  /// The person said they were leaving, so the phone rings as soon as they are gone.
  case onLeaving(phone: String)

  /// The person asked to be left alone, so the phone neither rings nor gets a notification.
  case doNotDisturb(phone: String)

  /// The phone keeps quiet until this hour of the day, from 0 to 23.
  case quiet(phone: String, untilHour: Int)

  /// The phone keeps quiet while an app records from the Mac's microphone.
  case microphoneInUse(phone: String)

  init?(_ state: HelperState) {
    guard case .ready(let phone) = state.phone else { return nil }
    self =
      if state.isNotToBeDisturbed {
        .doNotDisturb(phone: phone)
      } else if let quietHours = state.quietHours, quietHours.contains(state.hour) {
        .quiet(phone: phone, untilHour: quietHours.endHour)
      } else if state.isMicrophoneInUse {
        .microphoneInUse(phone: phone)
      } else if state.isLeaving {
        .onLeaving(phone: phone)
      } else {
        .whenAway(phone: phone)
      }
  }
}

extension HelperTrouble {
  /// The trouble to put right first: whatever stops every call, then what the last call met with.
  init?(_ state: HelperState) {
    if let reason = state.stopReason {
      self = .helperStopped(reason: reason)
    } else if let step = state.setup?.next {
      self = .stepMissing(step)
    } else if case .unregistered(let name) = state.phone {
      self = .phoneUnregistered(name: name)
    } else if case .failed(let reason) = state.call {
      self = .callFailed(reason: reason)
    } else if state.spending?.allowsCalls == false {
      self = .spendingLimitReached
    } else {
      return nil
    }
  }
}
