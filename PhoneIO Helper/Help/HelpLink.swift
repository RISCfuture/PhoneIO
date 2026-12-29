import SwiftUI

/// The system help button, a circled question mark, pointed at one topic in the help book.
struct HelpTopicLink: View {
  /// The topic in the book this button opens.
  let anchor: HelpAnchor

  var body: some View {
    HelpLink(anchor: anchor.rawValue)
      .help("Open this topic in PhoneIO Helper Help")
      .accessibilityIdentifier("helpButton-\(anchor.rawValue)")
  }
}

#Preview {
  HelpTopicLink(anchor: .setUp)
    .padding()
}
