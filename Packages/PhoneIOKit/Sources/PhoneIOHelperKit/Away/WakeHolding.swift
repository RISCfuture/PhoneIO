import IOKit.ps
import IOKit.pwr_mgt

/// Keeps the Mac from sleeping for want of input, and says what powers it.
protocol WakeHolding: Sendable {
  var isOnBattery: Bool { get async }

  /// Holds the Mac awake until ``allowSleep()``; holding it again changes nothing.
  func keepAwake() async

  func allowSleep() async
}

/// Holds the Mac awake with an IOKit power assertion.
actor SystemWake: WakeHolding {
  private static let reason = "A coding agent’s turn is waiting for an answer"

  private var assertion: IOPMAssertionID?

  var isOnBattery: Bool {
    let sources = unsafe IOPSCopyPowerSourcesInfo().takeRetainedValue()
    let providing = unsafe IOPSGetProvidingPowerSourceType(sources)?.takeUnretainedValue()
    return providing.map { $0 as String == kIOPSBatteryPowerValue } ?? false
  }

  func keepAwake() {
    guard assertion == nil else { return }
    var created = IOPMAssertionID()
    let status = unsafe IOPMAssertionCreateWithName(
      kIOPMAssertPreventUserIdleSystemSleep as CFString,
      IOPMAssertionLevel(kIOPMAssertionLevelOn),
      Self.reason as CFString,
      &created
    )
    if status == kIOReturnSuccess { assertion = created }
  }

  func allowSleep() {
    guard let assertion else { return }
    IOPMAssertionRelease(assertion)
    self.assertion = nil
  }
}
