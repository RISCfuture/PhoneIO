import PhoneIOHelperKit
import SwiftUI

/// What a call may do, and what calls may cost.
struct DuringCallsSection: View {
  let model: PreferencesModel

  var body: some View {
    Section {
      Toggle(isOn: model.binding(\.allowsSpokenYesWhileLocked)) {
        Text("Send on a spoken yes while my iPhone is locked")
        Text("Anyone who can talk into your locked iPhone can then instruct your agent.")
      }
      .accessibilityIdentifier("spokenYesWhileLockedToggle")
      DailyLimitField(limit: model.settings.spending.dailyLimitUSD) { limit in
        model.change { $0.spending.dailyLimitUSD = limit }
      }
    }
  }
}

/// The most a day’s calls may cost, saved on Return and on leaving the field, the tab or the window.
private struct DailyLimitField: View {
  private static let price = FloatingPointFormatStyle<Double>.Currency(code: "USD")
  private static let fieldWidth: CGFloat = 80

  @Environment(\.appearsActive)
  private var appearsActive

  let limit: Double
  let save: (Double) -> Void

  @State private var entry = ""
  @FocusState private var isEditing: Bool

  var body: some View {
    LabeledContent {
      TextField("Daily limit", text: $entry)
        .labelsHidden()
        .textFieldStyle(.roundedBorder)
        .multilineTextAlignment(.trailing)
        .frame(width: Self.fieldWidth)
        .focused($isEditing)
        .onChange(of: limit, initial: true) { show(limit) }
        .onChange(of: isEditing) { if !isEditing { commit() } }
        .onChange(of: appearsActive) { if !appearsActive { commit() } }
        .onSubmit(commit)
        .onDisappear(perform: commit)
        .accessibilityIdentifier("dailyLimitField")
    } label: {
      Text("Daily limit")
      Text("Your iPhone stops ringing once the day’s calls cost about this much.")
    }
  }

  /// Saves what was typed, or puts the limit back when that is no amount.
  private func commit() {
    let typed = (try? Self.price.parseStrategy.parse(entry)).map { max(0, $0) } ?? limit
    show(typed)
    if typed != limit { save(typed) }
  }

  private func show(_ amount: Double) {
    entry = amount.formatted(Self.price)
  }
}

#Preview {
  Form { DuringCallsSection(model: PreviewHelper.preferencesModel()) }
    .settingsPane()
}
