import AppKit
import PhoneIOCore
import PhoneIOHelperKit
import SwiftUI

/// A session in a line, which opens in place to show what it waits for and what can be done about
/// it.
struct SessionRow: View {
  let model: HelperModel
  let session: SessionSummary

  @State private var isExpanded: Bool

  /// What a waiting session asks or, once the row is open and shows that in full, the product
  /// that runs the session.
  private var summary: String {
    isExpanded ? session.key.product.name : session.waitingFor ?? session.key.product.name
  }

  var body: some View {
    DisclosureGroup(isExpanded: $isExpanded) {
      SessionDetail(model: model, session: session)
    } label: {
      LabeledContent {
        SessionState(session: session, date: model.lookedAt)
      } label: {
        Text(verbatim: session.projectName)
        Text(verbatim: summary)
          .lineLimit(1)
      }
      .togglesOnClick($isExpanded)
    }
  }

  /// - Parameter isExpanded: Whether the row starts out open.
  init(model: HelperModel, session: SessionSummary, isExpanded: Bool = false) {
    self.model = model
    self.session = session
    _isExpanded = State(initialValue: isExpanded)
  }
}

/// How long a session has waited or, for one that isn't waiting, what it is doing.
private struct SessionState: View {
  private static let minute = Duration.seconds(60)

  private static let briefly = Duration.UnitsFormatStyle.wait(width: .narrow)
  private static let inWords = Duration.UnitsFormatStyle.wait(width: .wide)

  let session: SessionSummary

  /// The moment the wait is counted to.
  let date: Date

  private var wait: Duration? {
    session.waitingSince.map { .seconds(max(0, date.timeIntervalSince($0))) }
  }

  var body: some View {
    if let wait {
      if wait < Self.minute {
        Text("<\(Self.minute, format: Self.briefly)")
          .monospaced()
          .accessibilityLabel(Text("Ready for less than a minute"))
      } else {
        Text(wait, format: Self.briefly)
          .monospaced()
          .accessibilityLabel(Text("Ready for \(wait, format: Self.inWords)"))
      }
    } else {
      Text(session.status.name)
    }
  }
}

/// What an opened session shows: its question in full, and its commands.
private struct SessionDetail: View {
  let model: HelperModel
  let session: SessionSummary

  var body: some View {
    if let waitingFor = session.waitingFor {
      Text(verbatim: waitingFor)
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }
    HStack {
      if session.status == .waiting {
        Button("Call Me About This") { model.callPhone(about: session) }
          .disabled(!model.canCall)
      }
      Spacer()
      FolderMenu(model: model, session: session)
    }
  }
}

/// The commands that act on the folder a session works in.
private struct FolderMenu: View {
  let model: HelperModel
  let session: SessionSummary

  private let windows = WindowOpener()

  private var folder: URL { URL(filePath: session.workingDirectory, directoryHint: .isDirectory) }

  var body: some View {
    Menu("Folder") {
      Button("Show in Finder") {
        NSWorkspace.shared.activateFileViewerSelecting([folder])
      }
      Button("Copy Path") {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(session.workingDirectory, forType: .string)
      }
      Divider()
      if model.shares(session) {
        Button("Folder Settings…") { windows.openSettings(.projects) }
      } else {
        Button("Share Folder with Calls…") {
          NSApplication.shared.activate()
          model.sharing.ask(about: folder)
        }
      }
    }
    .fixedSize()
  }
}

extension Duration.UnitsFormatStyle {
  /// A wait in its largest unit alone, from minutes to days, rounded down.
  fileprivate static func wait(width: UnitWidth) -> Self {
    .units(
      allowed: [.days, .hours, .minutes],
      width: width,
      maximumUnitCount: 1,
      fractionalPart: .hide(rounded: .down)
    )
  }
}

#Preview("Waiting") {
  Form {
    SessionRow(model: PreviewHelper.helperModel(), session: PreviewHelper.sessions[0])
  }
  .formStyle(.grouped)
}

#Preview("Opened") {
  Form {
    SessionRow(
      model: PreviewHelper.helperModel(),
      session: PreviewHelper.sessions[0],
      isExpanded: true
    )
  }
  .formStyle(.grouped)
}

#Preview("Working") {
  Form {
    SessionRow(model: PreviewHelper.helperModel(), session: PreviewHelper.sessions[1])
  }
  .formStyle(.grouped)
}
