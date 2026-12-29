import SwiftUI

/// The alerts that answer a command from the panel, which closes when the helper comes forward.
struct PanelAlerts: Scene {
  @Bindable var model: HelperModel
  @Bindable var sharing: FolderSharing

  var body: some Scene {
    FailureScene(failure: $model.failure)
    FailureScene(failure: $sharing.failure)

    AlertScene(
      Text(sharing.question?.title ?? ""),
      isPresented: $sharing.question.isPresent(),
      presenting: sharing.question
    ) { question in
      SharingButtons(question: question) { sharing.confirm(question) }
    } message: { question in
      Text(question.explanation)
    }
  }
}

/// Shows what went wrong until the person dismisses it.
private struct FailureScene: Scene {
  @Binding var failure: Failure?

  var body: some Scene {
    AlertScene(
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
