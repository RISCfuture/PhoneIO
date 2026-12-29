import SwiftUI

#if os(macOS)
  import AppKit
#endif

/// The spacing steps for views the app lays out itself.
///
/// Lists, forms, menus, toolbars and alerts keep the system’s metrics.
enum Rhythm {
  /// Between the lines of one thought.
  static let line: CGFloat = 4

  /// Between a symbol and its text, and between buttons.
  static let pair: CGFloat = 8

  /// Between the parts of a card or sheet.
  static let part: CGFloat = 12

  /// The default padding.
  static let inset: CGFloat = 16

  /// The margin of a Mac window or sheet, and between a card and the call controls.
  static let margin: CGFloat = 20

  /// Between the groups on the Welcome screen.
  static let group: CGFloat = 32
}

/// The app’s own symbols, drawn from the icon’s handset, which is bent into a prompt chevron.
enum BrandSymbol: String, CaseIterable {
  /// The handset and the crescent of its ring. Hierarchical rendering dims the crescent and
  /// monochrome rendering shows it solid.
  case signal = "phoneio.signal"

  /// The handset tilted between two arcs: the iPhone is ringing.
  case ringing = "phoneio.signal.ringing"

  /// The tilted handset cut out of a disc: a call is under way.
  case onCall = "phoneio.signal.oncall"

  /// The handset and an exclamation mark: calls can’t get through.
  case attention = "phoneio.signal.attention"

  /// The handset’s handle alone, a plain chevron: an instruction waiting to be sent.
  case prompt = "phoneio.prompt"

  /// The symbol as a SwiftUI image, which follows the surrounding font and foreground style.
  var image: Image { Image(rawValue) }

  #if os(macOS)
    /// The symbol as a template image, such as for a menu bar item.
    ///
    /// `nil` if the asset catalog lacks the symbol.
    var nsImage: NSImage? {
      let image = NSImage(symbolName: rawValue, bundle: .main, variableValue: 1)
      image?.isTemplate = true
      return image
    }
  #endif
}

/// The signal mark in the app icon’s colors, on a disc ringed in the signal color.
struct SignalMark: View {
  /// The disc’s diameter. The mark is half as tall.
  let side: CGFloat

  var ringWidth: CGFloat = 2

  var body: some View {
    BrandSymbol.signal.image
      .font(.system(size: side / 2))
      .symbolRenderingMode(.palette)
      .foregroundStyle(.white, Color(.signal))
      .frame(width: side, height: side)
      .background(Color(.nightRaised), in: .circle)
      .overlay { Circle().strokeBorder(Color(.signal), lineWidth: ringWidth) }
      .accessibilityHidden(true)
  }
}

#Preview("Symbols") {
  VStack(alignment: .leading, spacing: Rhythm.pair) {
    ForEach(BrandSymbol.allCases, id: \.self) { symbol in
      Label {
        Text(verbatim: symbol.rawValue)
      } icon: {
        symbol.image
      }
    }
    Label {
      Text(verbatim: "phone.fill")
    } icon: {
      Image(systemName: "phone.fill")
    }
  }
  .symbolRenderingMode(.hierarchical)
  .padding(Rhythm.inset)
}

#Preview("Mark") {
  SignalMark(side: 64).padding(Rhythm.inset)
}
