import PhoneIOCore
import Testing

@testable import PhoneIOHelperKit

struct `Summing up the helper’s state` {
  private static let allSet = SetupProgress(finished: Set(SetupStep.allCases))
  private static let overLimit = SpendingSummary(estimatedCostUSD: 5.2, dailyLimitUSD: 5)

  /// A helper with nothing left to do, whose person is at the Mac.
  private static let ready = HelperState(
    setup: allSet,
    phone: .ready(name: "iPhone"),
    quietHours: .init(startHour: 22, endHour: 8)
  )

  /// The overview of the ready helper once `change` is made to it.
  private static func overview(
    _ change: (inout HelperState) -> Void = { _ in }
  ) -> HelperOverview {
    var state = ready
    change(&state)
    return HelperOverview(state)
  }

  @Test
  func `says the phone will ring when nothing is wrong`() {
    let overview = Self.overview()

    #expect(overview.call == nil)
    #expect(overview.trouble == nil)
    #expect(overview.forecast == .whenAway(phone: "iPhone"))
    #expect(overview.condition == .idle)
  }

  @Test
  func `gives the reason that keeps the phone quiet longest`() {
    #expect(Self.overview { $0.isLeaving = true }.forecast == .onLeaving(phone: "iPhone"))

    let inMeeting = Self.overview {
      $0.isLeaving = true
      $0.isMicrophoneInUse = true
    }
    #expect(inMeeting.forecast == .microphoneInUse(phone: "iPhone"))

    let atNight = Self.overview {
      $0.isMicrophoneInUse = true
      $0.hour = 23
    }
    #expect(atNight.forecast == .quiet(phone: "iPhone", untilHour: 8))
  }

  @Test
  func `reports the trouble that stops every call before the others`() {
    var state = HelperState(
      call: .failed("No answer"),
      stopReason: "Already running",
      setup: .init(finished: [.agents], underWay: [.phone]),
      phone: .unregistered(name: "iPhone"),
      spending: Self.overLimit
    )
    var trouble: HelperTrouble? { HelperOverview(state).trouble }

    #expect(trouble == .helperStopped(reason: "Already running"))
    state.stopReason = nil
    #expect(trouble == .stepMissing(.openAIKey))
    state.setup = .init(finished: [.agents, .openAIKey, .projects], underWay: [.phone])
    #expect(trouble == .phoneUnregistered(name: "iPhone"))
    (state.setup, state.phone) = (Self.allSet, .ready(name: "iPhone"))
    #expect(trouble == .callFailed(reason: "No answer"))
    state.call = .idle
    #expect(trouble == .spendingLimitReached)
    state.spending = nil
    #expect(trouble == nil)
  }

  @Test
  func `never promises a ring or shows a calm symbol while there is trouble`() {
    let changes: [(inout HelperState) -> Void] = [
      { $0.stopReason = "Already running" },
      { $0.setup = .init(finished: []) },
      { $0.phone = .unregistered(name: "iPhone") },
      { $0.call = .failed("No answer") },
      { $0.spending = Self.overLimit }
    ]
    for change in changes {
      let overview = Self.overview {
        $0.waitingSessions = 2
        change(&$0)
      }
      #expect(overview.forecast == nil)
      #expect(overview.condition == overview.trouble.map(HelperCondition.needsAttention))
    }
  }

  @Test(arguments: [
    (CallPhase.ringing(about: nil), HelperOverview.LiveCall.ringing, HelperCondition.ringing),
    (.underWay(about: nil), .underWay, .onCall)
  ])
  func `puts a call before trouble and waiting sessions`(
    phase: CallPhase,
    call: HelperOverview.LiveCall,
    condition: HelperCondition
  ) {
    let overview = Self.overview {
      $0.call = phase
      $0.setup = .init(finished: [])
      $0.waitingSessions = 2
    }

    #expect(overview.call == call)
    #expect(overview.trouble == .stepMissing(.agents))
    #expect(overview.forecast == nil)
    #expect(overview.condition == condition)
  }

  @Test
  func `counts the sessions waiting when nothing is wrong`() {
    #expect(Self.overview { $0.waitingSessions = 2 }.condition == .waiting(sessions: 2))
  }

  @Test
  func `says nothing of the setup or the phone before they are known`() {
    let overview = HelperOverview(HelperState())

    #expect(overview.trouble == nil)
    #expect(overview.forecast == nil)
    #expect(overview.condition == .idle)
  }

  @Test(arguments: [(0, false), (0.004, false), (0.006, true)])
  func `shows spending once it comes to a cent`(cost: Double, isShown: Bool) {
    let overview = Self.overview {
      $0.spending = .init(estimatedCostUSD: cost, dailyLimitUSD: 5)
    }

    #expect((overview.spending != nil) == isShown)
  }
}

struct `Counting setup steps` {
  @Test
  func `passes over a step that waits on the phone without calling the setup done`() {
    let waiting = SetupProgress(finished: [.agents, .openAIKey], underWay: [.phone])
    #expect(waiting.next == .projects)
    #expect(waiting.doneCount == 2)

    let shared = SetupProgress(finished: waiting.finished.union([.projects]), underWay: [.phone])
    #expect(shared.next == nil)
    #expect(!shared.isComplete)
  }

  @Test
  func `offers the earliest step left, whatever was done after it`() {
    #expect(SetupProgress(finished: [.agents, .phone]).next == .openAIKey)
  }
}

struct `Telling how far the phone has come` {
  @Test
  func `needs the relay’s grant only when ringing through a relay`() {
    var settings = HelperSettings()
    #expect(settings.phoneStanding == .unpaired)

    settings.phone = .init(name: "iPhone", pushToken: nil)
    #expect(settings.phoneStanding == .unpaired)

    settings.phone = .init(name: "iPhone", pushToken: "00")
    #expect(settings.phoneStanding == .unregistered(name: "iPhone"))

    settings.push = .init(
      keyIdentifier: "KEY",
      teamIdentifier: "TEAM",
      appIdentifier: "app",
      isProduction: false
    )
    #expect(settings.phoneStanding == .ready(name: "iPhone"))
  }
}

struct `Reading the stored Settings tab` {
  @Test
  func `opens Ringing for the Calling tab of earlier versions`() {
    #expect(SettingsTab(rawValue: "calling") == .ringing)
  }

  @Test(arguments: SettingsTab.allCases)
  func `finds each tab again by the name it is stored under`(tab: SettingsTab) {
    #expect(SettingsTab(rawValue: tab.rawValue) == tab)
  }

  @Test
  func `refuses a name no tab has had`() {
    #expect(SettingsTab(rawValue: "sounds") == nil)
  }
}
