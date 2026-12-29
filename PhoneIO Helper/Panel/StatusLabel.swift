import AppKit
import PhoneIOHelperKit
import SwiftUI

/// The helper's menu bar item: a symbol for its state, with the number of sessions waiting.
struct StatusLabel: View {
  let condition: HelperCondition

  /// The symbol, described by the state, since the menu bar takes what VoiceOver says from the
  /// image itself and passes over the view’s label.
  private var symbol: NSImage? {
    let image = condition.symbol.nsImage?
      .menuBarTemplate(dimsSignal: condition.dimsSignal)
    image?.accessibilityDescription = String(localized: condition.summary)
    return image
  }

  var body: some View {
    HStack {
      if let symbol {
        Image(nsImage: symbol)
          .accessibilityLabel(Text(condition.summary))
      }
      if case .waiting(let sessions) = condition {
        Text(sessions, format: .number)
      }
    }
  }
}

extension NSImage {
  /// The width of the widest of the helper's symbols in the menu bar.
  private static let menuBarWidth: CGFloat = 22

  /// The symbol as a template image of one width for every state, so that the item stays put and the
  /// handset holds still when the state changes. The menu bar applies neither a view's frame nor its
  /// symbol rendering mode, so both are drawn into the image.
  fileprivate func menuBarTemplate(dimsSignal: Bool) -> NSImage {
    let size = SymbolConfiguration(
      pointSize: NSFont.menuBarFont(ofSize: 0).pointSize,
      weight: .regular
    )
    let rendering =
      dimsSignal ? SymbolConfiguration(hierarchicalColor: .black) : .preferringMonochrome()
    let glyph = withSymbolConfiguration(size.applying(rendering)) ?? self
    let canvas = NSSize(width: max(Self.menuBarWidth, glyph.size.width), height: glyph.size.height)
    let template = NSImage(size: canvas, flipped: false) { _ in
      glyph.draw(in: NSRect(origin: .zero, size: glyph.size))
      return true
    }
    template.isTemplate = true
    return template
  }
}

#Preview("Idle") {
  StatusLabel(condition: .idle).padding()
}

#Preview("Waiting") {
  StatusLabel(condition: .waiting(sessions: 2)).padding()
}

#Preview("Ringing") {
  StatusLabel(condition: .ringing).padding()
}

#Preview("On a call") {
  StatusLabel(condition: .onCall).padding()
}

#Preview("Needs attention") {
  StatusLabel(condition: .needsAttention(.stepMissing(.openAIKey))).padding()
}
