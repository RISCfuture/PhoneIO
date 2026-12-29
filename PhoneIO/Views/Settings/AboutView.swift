import SwiftUI

/// The app’s version, its pages on the web and the open-source software it uses.
struct AboutView: View {
  var body: some View {
    Form {
      Section {
        LabeledContent("Version", value: Bundle.main.versionAndBuild)
          .accessibilityIdentifier("version")
        Link("Support", destination: AppLink.support)
        Link("Privacy Policy", destination: AppLink.privacyPolicy)
        Link("Source Code", destination: AppLink.source)
      } footer: {
        Text("Copyright © 2026 Tim Morgan")
      }
      AcknowledgmentsSection()
    }
    .navigationTitle("About PhoneIO")
    .navigationBarTitleDisplayMode(.inline)
  }
}

extension Bundle {
  /// The version people see, with the build number, such as “1.0 (12)”.
  fileprivate var versionAndBuild: String {
    let version = object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    let build = object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
    return "\(version) (\(build))"
  }
}

#Preview {
  NavigationStack { AboutView() }
}
