import SwiftUI

extension LabelStyle where Self == HangingLabelStyle {
  /// The icon right beside the first line of the title, with any further lines hanging under it.
  ///
  /// A list’s own label style gives the icon a column of the list’s choosing instead.
  static var hanging: Self { Self() }
}

/// See ``SwiftUI/LabelStyle/hanging``.
struct HangingLabelStyle: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: Rhythm.pair) {
      configuration.icon
      configuration.title
    }
  }
}
