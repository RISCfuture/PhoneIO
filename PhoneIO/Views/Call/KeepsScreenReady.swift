import SwiftUI

extension View {
  /// Keeps the phone from locking during a call, since a spoken yes counts only while it is
  /// unlocked, and turns the screen off while the phone is held to the ear.
  func keepsScreenReady(isOnSpeaker: Bool) -> some View {
    onAppear {
      UIApplication.shared.isIdleTimerDisabled = true
      UIDevice.current.isProximityMonitoringEnabled = !isOnSpeaker
    }
    .onChange(of: isOnSpeaker) {
      UIDevice.current.isProximityMonitoringEnabled = !isOnSpeaker
    }
    .onDisappear {
      UIApplication.shared.isIdleTimerDisabled = false
      UIDevice.current.isProximityMonitoringEnabled = false
    }
  }
}
