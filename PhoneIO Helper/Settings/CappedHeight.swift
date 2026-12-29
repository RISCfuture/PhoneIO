import SwiftUI

/// Makes a view as tall as it would like to be, up to a limit.
struct CappedHeight: Layout {
  /// The tallest a Settings pane may be for its window to fit a 13-inch display.
  static let settingsPaneLimit: CGFloat = 580

  let limit: CGFloat

  func sizeThatFits(
    proposal: ProposedViewSize,
    subviews: Subviews,
    cache _: inout Void
  ) -> CGSize {
    guard let content = subviews.first else { return .zero }
    let ideal = content.sizeThatFits(.init(width: proposal.width, height: nil))
    return .init(width: ideal.width, height: min(ideal.height, limit))
  }

  func placeSubviews(
    in bounds: CGRect,
    proposal _: ProposedViewSize,
    subviews: Subviews,
    cache _: inout Void
  ) {
    subviews.first?.place(at: bounds.origin, proposal: .init(bounds.size))
  }
}
