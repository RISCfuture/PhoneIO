import PhoneIOHelperKit
import SwiftUI

/// The hours in which the phone never rings.
struct QuietHoursSection: View {
  let model: PreferencesModel

  private var isQuiet: Binding<Bool> {
    Binding {
      model.settings.away.quietHours != nil
    } set: { isQuiet in
      model.change { $0.away.quietHours = isQuiet ? AwayPolicy().quietHours : nil }
    }
  }

  var body: some View {
    Section {
      Toggle("Never ring during quiet hours", isOn: isQuiet)
        .accessibilityIdentifier("quietHoursToggle")
      if let hours = model.settings.away.quietHours {
        LabeledContent("Hours") {
          HourPicker(title: "Start of quiet hours", hour: binding(\.startHour, of: hours))
            .accessibilityIdentifier("quietStartPicker")
          Text("to")
          HourPicker(title: "End of quiet hours", hour: binding(\.endHour, of: hours))
            .accessibilityIdentifier("quietEndPicker")
        }
      }
    } header: {
      Text("Quiet hours")
    } footer: {
      Text("Sessions that are ready for you during quiet hours send a notification instead.")
    }
  }

  private func binding(
    _ keyPath: any WritableKeyPath<QuietHours, Int> & Sendable,
    of hours: QuietHours
  ) -> Binding<Int> {
    Binding {
      hours[keyPath: keyPath]
    } set: { hour in
      model.change { $0.away.quietHours?[keyPath: keyPath] = hour }
    }
  }
}

private struct HourPicker: View {
  private static let hoursOfDay = 0..<24

  let title: LocalizedStringResource
  @Binding var hour: Int

  var body: some View {
    Picker(selection: $hour) {
      ForEach(Self.hoursOfDay, id: \.self) { hour in
        Text(QuietHours.time(of: hour), format: .dateTime.hour().minute()).tag(hour)
      }
    } label: {
      Text(title)
    }
    .labelsHidden()
    .fixedSize()
  }
}

extension QuietHours {
  /// The time today at which an hour of the day begins.
  static func time(of hour: Int) -> Date {
    Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: .now) ?? .now
  }
}

#Preview {
  Form { QuietHoursSection(model: PreviewHelper.preferencesModel()) }
    .settingsPane()
}
