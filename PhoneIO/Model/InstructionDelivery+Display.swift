import PhoneIOCore
import SwiftUI

extension InstructionDelivery.Failure {
  /// What the person is told about the attempt.
  ///
  /// - Parameter mac: The paired Mac's name.
  func report(mac: String) -> Text {
    switch self {
      case .notAuthenticated:
        notSent(String(localized: "This iPhone couldn’t confirm that it’s you."))
      case .helperUnreachable: notSent(String(localized: "\(mac) isn’t reachable."))
      case .refused: notSent(String(localized: "The session didn’t take it."))
      case .unconfirmed: Text("\(mac) didn’t confirm it. It may have been sent.")
    }
  }

  private func notSent(_ reason: String) -> Text {
    Text("**Not sent.** \(reason)")
  }
}
