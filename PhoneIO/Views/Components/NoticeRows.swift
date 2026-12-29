import SwiftUI

/// The rows of a notice: what the person has to put right, then a button for each thing they can do
/// about it. They go in a list section of their own.
struct NoticeRows: View {
  let notice: Notice

  /// Shows the paired Mac in the app's own settings.
  let showPairedMac: () -> Void

  var body: some View {
    NoticeText(notice: notice)
    ForEach(notice.actions) { action in
      NoticeButton(action: action, showPairedMac: showPairedMac)
    }
  }
}

private struct NoticeText: View {
  let notice: Notice

  private var symbolStyle: Color {
    if case .macUnreachable = notice { Color(.caution) } else { .primary }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Rhythm.pair) {
      Label {
        Text(notice.title)
      } icon: {
        Image(systemName: notice.symbolName)
          .foregroundStyle(symbolStyle)
          .accessibilityHidden(true)
      }
      .labelStyle(.hanging)
      .font(.headline)
      Text(notice.message)
        .font(.subheadline)
    }
    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("notice-\(notice.id)")
  }
}

private struct NoticeButton: View {
  let action: Notice.Action
  let showPairedMac: () -> Void

  @Environment(AppModel.self)
  private var model
  @Environment(\.openURL)
  private var openURL

  private var isUnderWay: Bool { action == .tryAgain && model.isRefreshing }

  var body: some View {
    Button(action: perform) {
      HStack {
        Text(action.title)
        Spacer()
        if isUnderWay { ProgressView() }
      }
    }
    .disabled(isUnderWay)
    .accessibilityIdentifier(action.id)
  }

  private func perform() {
    switch action {
      case .tryAgain: Task { await model.refresh() }
      case .showPairedMac: showPairedMac()
      case .openSettings, .openNotificationSettings: action.settingsPage.map { openURL($0) }
    }
  }
}

#Preview {
  List {
    ForEach(
      [Notice.macUnreachable(name: "Studio"), .microphoneDenied, .notificationsDenied]
    ) { notice in
      Section { NoticeRows(notice: notice) {} }
    }
  }
  .environment(PreviewHelper.model())
}
