import SwiftUI

/// Picks a length of time from sensible choices.
struct WaitPicker: View {
  let title: LocalizedStringResource
  let choices: [Int]
  @Binding var seconds: Int

  /// The choices, with the present value among them even when it was set elsewhere.
  private var offered: [Int] { Set(choices + [seconds]).sorted() }

  var body: some View {
    Picker(selection: $seconds) {
      ForEach(offered, id: \.self) { seconds in
        Text(verbatim: Self.name(of: seconds)).tag(seconds)
      }
    } label: {
      Text(title)
    }
  }

  private static func name(of seconds: Int) -> String {
    seconds == 0
      ? String(localized: "No wait")
      : Duration.seconds(seconds)
        .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
  }
}

#Preview {
  Form {
    WaitPicker(title: "Time without input", choices: [30, 60, 300], seconds: .constant(90))
  }
  .settingsPane()
}
