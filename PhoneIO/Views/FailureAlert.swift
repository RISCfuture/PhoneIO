import SwiftUI

extension View {
  /// Explains what went wrong until the person dismisses it, which clears `failure`.
  func failureAlert(_ failure: Binding<(some LocalizedError)?>) -> some View {
    modifier(FailureAlert(failure: failure))
  }
}

private struct FailureAlert<Failure: LocalizedError>: ViewModifier {
  @Binding var failure: Failure?

  func body(content: Content) -> some View {
    content.alert(
      isPresented: .constant(failure != nil),
      error: failure
    ) { _ in
      Button("OK") { failure = nil }
    } message: { failure in
      Text(
        [failure.failureReason, failure.recoverySuggestion].compactMap(\.self).joined(
          separator: " "
        )
      )
    }
  }
}

#Preview {
  @Previewable @State var failure: CallFailure? = .couldNotConnect
  Text(verbatim: "PhoneIO")
    .failureAlert($failure)
}
