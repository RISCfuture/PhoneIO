import PhoneIOHelperKit
import SwiftUI

/// The top of the panel: the helper's state in a line, the way to put right what is wrong, and the
/// two switches that say when a call is wanted.
struct StatusSection: View {
  let model: HelperModel

  private let windows = WindowOpener()

  private var isLeaving: Binding<Bool> {
    Binding {
      model.isLeaving
    } set: { isLeaving in
      model.setLeaving(isLeaving)
    }
  }

  private var isNotToBeDisturbed: Binding<Bool> {
    Binding {
      model.preferences.settings.away.doNotDisturb
    } set: { isNotToBeDisturbed in
      model.preferences.change { $0.away.doNotDisturb = isNotToBeDisturbed }
    }
  }

  var body: some View {
    Section {
      PanelHeader(overview: model.overview)
      if let trouble = model.overview.trouble {
        TroubleRemedy(trouble: trouble) {
          windows.open($0, for: model)
        } dismiss: {
          model.dismissFailedCall()
        }
      }
      Toggle("I’m Leaving", isOn: isLeaving)
        .disabled(model.serverFailure != nil)
        .accessibilityIdentifier("leavingToggle")
      Toggle("Do Not Disturb", isOn: isNotToBeDisturbed)
        .accessibilityIdentifier("doNotDisturbToggle")
    }
  }
}

/// The helper's mark and name over the line that sums up its state.
struct PanelHeader: View {
  private static let markSide: CGFloat = 28
  private static let ringWidth: CGFloat = 1.5

  let overview: HelperOverview

  var body: some View {
    Label {
      Text(verbatim: "PhoneIO")
      if let statusLine = overview.statusLine {
        Text(statusLine)
      }
    } icon: {
      SignalMark(side: Self.markSide, ringWidth: Self.ringWidth)
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("panelStatus")
  }
}

/// The command that leads to where a trouble is put right, or that lays a failed call to rest.
private struct TroubleRemedy: View {
  let trouble: HelperTrouble
  let follow: (HelperTrouble.Destination) -> Void
  let dismiss: () -> Void

  var body: some View {
    if let remedy = trouble.remedy, let destination = trouble.destination {
      Button(remedy) { follow(destination) }
        .accessibilityIdentifier("troubleButton")
    } else if case .callFailed = trouble {
      Button("Dismiss", action: dismiss)
    }
  }
}

#Preview("Ready") {
  Form {
    PanelHeader(
      overview: .init(
        .init(
          phone: .ready(name: "iPhone"),
          spending: .init(estimatedCostUSD: 1.35, dailyLimitUSD: 5)
        )
      )
    )
  }
  .formStyle(.grouped)
}

#Preview("On a call") {
  Form {
    PanelHeader(overview: .init(.init(call: .underWay(about: nil))))
  }
  .formStyle(.grouped)
}

#Preview("Stopped") {
  Form {
    PanelHeader(overview: .init(.init(stopReason: "Another copy of PhoneIO Helper is running.")))
  }
  .formStyle(.grouped)
}
