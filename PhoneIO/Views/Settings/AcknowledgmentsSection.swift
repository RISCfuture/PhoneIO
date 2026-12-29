import SwiftUI

/// Lists the open-source software in the app, each leading to its licence in full.
struct AcknowledgmentsSection: View {
  var body: some View {
    Section("Acknowledgments") {
      ForEach(Component.allCases) { component in
        NavigationLink {
          LicenseView(component: component)
        } label: {
          LabeledContent(component.name, value: component.licenseName)
        }
        .accessibilityIdentifier("license-\(component.rawValue)")
      }
    }
  }
}

private struct LicenseView: View {
  let component: Component

  var body: some View {
    ScrollView {
      Text(component.license)
        .font(.footnote)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }
    .navigationTitle(component.name)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      Link("Source", destination: component.source)
    }
  }
}

/// An open-source component that ships in the app.
private enum Component: String, CaseIterable, Identifiable {
  case webRTC = "WebRTC"
  case sentry = "Sentry"

  var id: Self { self }

  var name: String { rawValue }

  var licenseName: String {
    switch self {
      case .webRTC: "BSD 3-Clause"
      case .sentry: "MIT"
    }
  }

  var source: URL {
    switch self {
      case .webRTC: AppLink.webRTC
      case .sentry: AppLink.sentry
    }
  }

  /// The licence’s full text, which its terms require the app to carry.
  var license: String {
    guard let file = Bundle.main.url(forResource: rawValue, withExtension: "txt"),
      let text = try? String(contentsOf: file, encoding: .utf8)
    else { preconditionFailure("The app is built with the licence of \(rawValue)") }
    return text
  }
}

#Preview {
  NavigationStack {
    Form { AcknowledgmentsSection() }
  }
}

#Preview("Licence") {
  NavigationStack { LicenseView(component: .webRTC) }
}
