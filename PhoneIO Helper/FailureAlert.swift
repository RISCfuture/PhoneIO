import SwiftUI

extension View {
  /// Shows what went wrong until the person dismisses it, which clears `failure`.
  func failureAlert(_ failure: Binding<Failure?>) -> some View {
    modifier(FailureAlert(failure: failure))
  }
}

private struct FailureAlert: ViewModifier {
  @Binding var failure: Failure?

  func body(content: Content) -> some View {
    content.alert(
      Text(failure?.title ?? ""),
      isPresented: $failure.isPresent(),
      presenting: failure
    ) { _ in
      Button("OK", role: .cancel) {}
    } message: { failure in
      Text(failure.detail)
    }
  }
}

extension Binding {
  /// Whether there is a value; setting it to `false` clears the value.
  func isPresent<Wrapped>() -> Binding<Bool> where Value == Wrapped? {
    Binding<Bool> {
      wrappedValue != nil
    } set: { isPresent in
      if !isPresent { wrappedValue = nil }
    }
  }
}

#Preview {
  @Previewable @State var failure: Failure?
  Button {
    failure = .init(title: "Couldn’t place the call.", detail: "Another call is under way.")
  } label: {
    Text(verbatim: "Place a Call")
  }
  .padding()
  .failureAlert($failure)
}
