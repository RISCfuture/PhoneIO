import SwiftUI

/// What each side has said, kept at the newest words unless the person scrolls back, when a button
/// leads there again.
struct CaptionList<Footer: View>: View {
  let captions: [Caption]

  /// Whether the footer holds an instruction the person has yet to send.
  var footerAwaitsPerson = false

  /// What follows the newest caption.
  @ViewBuilder let footer: Footer

  @State private var position = ScrollPosition(edge: .bottom)
  @State private var followsNewest = true
  @State private var showsEnd = true
  @State private var showsFooter = false

  private var isScrolledBack: Bool { !followsNewest && !showsEnd }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Rhythm.inset) {
        ForEach(captions) { CaptionRow(caption: $0, isNewest: $0.id == captions.last?.id) }
        footer
          .onScrollVisibilityChange(threshold: 0.1) { showsFooter = $0 }
          .onDisappear { showsFooter = false }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding()
    }
    .defaultScrollAnchor(.bottom, for: .sizeChanges)
    .scrollPosition($position)
    .onScrollGeometryChange(for: [CGFloat].self) { geometry in
      [geometry.containerSize.height, geometry.contentSize.height]
    } action: { _, _ in
      if followsNewest { position.scrollTo(edge: .bottom) }
    }
    .onScrollGeometryChange(for: Bool.self, of: \.isAtEnd) { _, isAtEnd in
      showsEnd = isAtEnd
    }
    .onScrollPhaseChange { _, phase, context in
      switch phase {
        case .interacting: followsNewest = false
        case .idle: if context.geometry.isAtEnd { followsNewest = true }
        default: break
      }
    }
    .mask { EdgeFade() }
    .accessibilityIdentifier("captions")
    .overlay(alignment: .bottom) {
      if isScrolledBack {
        LatestButton(leadsToInstruction: footerAwaitsPerson && !showsFooter, action: followNewest)
      }
    }
    .animation(.default, value: isScrolledBack)
  }

  private func followNewest() {
    followsNewest = true
    withAnimation { position.scrollTo(edge: .bottom) }
  }
}

/// Lets the captions fade out where they pass under what is above and below them.
private struct EdgeFade: View {
  var body: some View {
    VStack(spacing: 0) {
      LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
        .frame(height: Rhythm.inset)
      Color.black
      LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
        .frame(height: Rhythm.inset)
    }
  }
}

/// Returns to the newest words, or to the instruction that waits below them.
private struct LatestButton: View {
  let leadsToInstruction: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Group {
        if leadsToInstruction {
          Text("Instruction Ready")
            .font(.headline)
        } else {
          Text("Latest")
        }
      }
      .foregroundStyle(.primary)
    }
    .buttonStyle(.glassProminent)
    .tint(Color(.nightRaised))
    .controlSize(.large)
    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    .padding(.bottom, Rhythm.pair)
    .transition(.opacity)
    .accessibilityIdentifier("latest-captions")
  }
}

extension ScrollGeometry {
  /// Whether the last of the content is in view, give or take the padding after it.
  fileprivate var isAtEnd: Bool {
    visibleRect.maxY >= contentSize.height - Rhythm.inset
  }
}

/// One side’s words under its name: the agent’s at the leading edge and the person’s at the trailing.
private struct CaptionRow: View {
  let caption: Caption

  /// Whether nothing has been said since, which sets the words apart from the older ones.
  let isNewest: Bool

  private var isPerson: Bool { caption.speaker == .person }

  var body: some View {
    VStack(alignment: isPerson ? .trailing : .leading, spacing: Rhythm.line) {
      Group {
        switch caption.speaker {
          case .agent: Text(verbatim: "PhoneIO")
          case .person: Text("You")
        }
      }
      .font(.subheadline.weight(.semibold))
      .foregroundStyle(.secondary)
      Text(caption.text)
        .font(.title3)
        .foregroundStyle(isNewest ? .primary : .secondary)
    }
    .multilineTextAlignment(isPerson ? .trailing : .leading)
    .frame(maxWidth: .infinity, alignment: isPerson ? .trailing : .leading)
    .accessibilityElement(children: .combine)
  }
}

#Preview("Captions") {
  CaptionList(captions: PreviewHelper.captions) {}
}

#Preview("Nothing said yet") {
  CaptionList(captions: []) {}
}
