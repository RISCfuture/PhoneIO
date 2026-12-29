import SwiftUI

/// The layout every sheet shares: a title, one line of explanation where the title leaves
/// something unsaid, and the content, over a footer
/// with the help button, if the help book covers the sheet, at the left and the sheet’s buttons at
/// the right.
struct SheetScaffold<Content: View, Actions: View>: View {
  let title: LocalizedStringResource
  var explanation: LocalizedStringResource?
  let helpAnchor: HelpAnchor?
  var size = SheetSize.form

  @ContentBuilder let content: Content

  /// Cancel, then the default button.
  @ContentBuilder let actions: Actions

  var body: some View {
    VStack(alignment: .leading, spacing: Rhythm.part) {
      VStack(alignment: .leading, spacing: Rhythm.line) {
        Text(title)
          .font(.headline)
          .accessibilityAddTraits(.isHeader)
        if let explanation {
          Text(explanation)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      content
        .frame(maxWidth: .infinity, alignment: .leading)
      HStack(spacing: Rhythm.pair) {
        if let helpAnchor {
          HelpTopicLink(anchor: helpAnchor)
        }
        Spacer()
        actions
      }
    }
    .padding(Rhythm.margin)
    .modifier(SheetFrame(size: size))
  }
}

/// How large a sheet is.
enum SheetSize {
  /// A form or a pairing code: a fixed width, as tall as what it holds.
  case form

  /// Something long to read, such as diffs, which the person may resize.
  case document
}

private struct SheetFrame: ViewModifier {
  private static let formWidth: CGFloat = 460
  private static let documentMinimum = CGSize(width: 640, height: 360)
  private static let documentIdealHeight: CGFloat = 480

  let size: SheetSize

  func body(content: Content) -> some View {
    switch size {
      case .form:
        content
          .frame(width: Self.formWidth)
          .fixedSize(horizontal: false, vertical: true)
      case .document:
        content
          .frame(
            minWidth: Self.documentMinimum.width,
            idealWidth: Self.documentMinimum.width,
            maxWidth: .infinity,
            minHeight: Self.documentMinimum.height,
            idealHeight: Self.documentIdealHeight,
            maxHeight: .infinity
          )
    }
  }
}

#Preview("Form") {
  SheetScaffold(
    title: "A sheet title",
    explanation: "One line that says what the sheet is for.",
    helpAnchor: .setUp
  ) {
    Text(verbatim: "Content")
  } actions: {
    Button("Cancel", role: .cancel) {}
    Button("Save") {}
      .keyboardShortcut(.defaultAction)
  }
}
