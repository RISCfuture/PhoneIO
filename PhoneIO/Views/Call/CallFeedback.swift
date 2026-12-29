import SwiftUI

extension View {
  /// Marks a call’s connecting, its end and each instruction sent with a tap the person can feel.
  func callFeedback(for call: OngoingCall?) -> some View {
    sensoryFeedback(trigger: call?.phase) { previous, phase in
      switch (previous, phase) {
        case (_, .talking): .impact(weight: .medium)
        case (.some, nil): .impact(weight: .heavy)
        default: nil
      }
    }
    .sensoryFeedback(.success, trigger: call?.isDraftSent == true) { _, isSent in isSent }
  }
}
