import SwiftUI

/// A sheet crediting the packages the app builds on, opened from the About window.
struct AcknowledgementsSheet: View {
  @Environment(\.dismiss)
  private var dismiss

  var body: some View {
    SheetScaffold(
      title: "Acknowledgments",
      helpAnchor: nil,
      size: .document
    ) {
      List(Acknowledgement.packages) { package in
        LabeledContent {
          Text(verbatim: package.license)
        } label: {
          Link(package.name, destination: package.url)
        }
      }
      .alternatingRowBackgrounds()
      .accessibilityIdentifier("about.acknowledgements.list")
    } actions: {
      Button("Done") { dismiss() }
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier("about.acknowledgements.done")
    }
    .onExitCommand { dismiss() }
  }
}

#Preview {
  AcknowledgementsSheet()
}
