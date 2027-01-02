import AppKit
import SwiftUI

/// The custom About window: the app's identity, links, and a button to its acknowledgements.
struct AboutView: View {
  private static let iconSide: CGFloat = 96
  private static let inset: CGFloat = 24

  private let info = AppInfo.current
  @State private var isShowingAcknowledgements = false

  var body: some View {
    VStack(spacing: 20) {
      Image(nsImage: NSApplication.shared.applicationIconImage)
        .resizable()
        .frame(width: Self.iconSide, height: Self.iconSide)
        .accessibilityLabel("PhoneIO Helper app icon")

      VStack(spacing: 4) {
        Text(verbatim: info.name).font(.title2).bold()
        Text("Calls your iPhone when a coding session is ready for you.")
          .font(.callout)
        Text("Version \(info.version) (\(info.build))")
          .font(.callout)
          .foregroundStyle(.secondary)
          .accessibilityIdentifier("about.version")
        Text(verbatim: info.copyright)
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
      .textSelection(.enabled)

      HStack(spacing: 20) {
        Link("Website", destination: AppLinks.website)
          .accessibilityIdentifier("about.website")
        Link("Privacy Policy", destination: AppLinks.privacyPolicy)
          .accessibilityIdentifier("about.privacyPolicy")
        Link("Source Code", destination: AppLinks.sourceCode)
          .accessibilityIdentifier("about.sourceCode")
      }

      Button("Acknowledgments") { isShowingAcknowledgements = true }
        .accessibilityIdentifier("about.acknowledgements")
    }
    .fixedSize()
    .padding(Self.inset)
    .frame(minWidth: 360)
    .sheet(isPresented: $isShowingAcknowledgements) {
      AcknowledgementsSheet()
    }
  }
}

#Preview {
  AboutView()
}
