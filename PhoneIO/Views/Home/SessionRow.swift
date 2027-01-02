import PhoneIOCore
import SwiftUI

/// One session at a glance: its project, what it is doing and what it is asking.
struct SessionRow: View {
  let session: SessionSummary

  /// Whether the Mac still vouches for the session.
  var isCurrent = true

  @Environment(\.dynamicTypeSize)
  private var dynamicTypeSize

  private var previewLines: Int { dynamicTypeSize.isAccessibilitySize ? 4 : 2 }

  private var isWaiting: Bool { isCurrent && session.status == .waiting }

  var body: some View {
    HStack(alignment: .top, spacing: Rhythm.part) {
      SessionTile(status: session.status, isCurrent: isCurrent)
      VStack(alignment: .leading, spacing: Rhythm.line) {
        Text(session.projectName)
          .font(isWaiting ? .headline : .body)
        SessionStatusText(session: session, isCurrent: isCurrent, namesAgent: true)
          .font(.subheadline)
          .foregroundStyle(.secondary)
        if isWaiting, let question = session.finishedTurn?.answer {
          Text(AgentMarkdown.closingWords(of: question))
            .font(.subheadline)
            .lineLimit(previewLines)
        }
      }
      .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }
    .accessibilityElement(children: .combine)
  }
}

/// A small tile in the app icon’s manner that shows a session’s state at a glance: the signal mark
/// on the night while the session waits, and a quiet glyph otherwise.
private struct SessionTile: View {
  private static let cornerRadius: CGFloat = 10

  let status: SessionStatus
  let isCurrent: Bool

  @ScaledMetric(relativeTo: .headline)
  private var side: CGFloat = 40
  @ScaledMetric(relativeTo: .headline)
  private var glyphSize: CGFloat = 20

  private var isWaiting: Bool { isCurrent && status == .waiting }

  var body: some View {
    Group {
      if isWaiting {
        BrandSymbol.signal.image
          .symbolRenderingMode(.palette)
          .foregroundStyle(.white, Color(.signal))
          .frame(width: side, height: side)
          .background(Color(.nightRaised))
      } else {
        status.glyph
          .foregroundStyle(.secondary)
          .frame(width: side, height: side)
          .background(.fill.tertiary)
      }
    }
    .font(.system(size: glyphSize, weight: .medium))
    .clipShape(.rect(cornerRadius: Self.cornerRadius))
    .accessibilityHidden(true)
  }
}

extension SessionStatus {
  fileprivate var glyph: Image {
    switch self {
      case .waiting: BrandSymbol.signal.image
      case .working: Image(systemName: "ellipsis")
      case .idle: Image(systemName: "moon.zzz")
      case .interrupted: Image(systemName: "stop.fill")
    }
  }
}

/// What a session is doing and, when it is waiting, for how long; or what it was doing when the Mac
/// was last heard from. A session waiting now carries the app’s mark, in the Signal color.
struct SessionStatusLabel: View {
  let session: SessionSummary
  var isCurrent = true

  /// Whether the line ends with the name of the agent running the session.
  var namesAgent = false

  private var isWaiting: Bool { isCurrent && session.status == .waiting }

  var body: some View {
    if isWaiting {
      Label {
        SessionStatusText(session: session, isCurrent: isCurrent, namesAgent: namesAgent)
      } icon: {
        BrandSymbol.signal.image
          .symbolRenderingMode(.monochrome)
          .foregroundStyle(.signalText)
          .accessibilityHidden(true)
      }
      .labelStyle(.hanging)
      .foregroundStyle(.secondary)
    } else {
      SessionStatusText(session: session, isCurrent: isCurrent, namesAgent: namesAgent)
        .foregroundStyle(.secondary)
    }
  }
}

private struct SessionStatusText: View {
  let session: SessionSummary
  let isCurrent: Bool
  let namesAgent: Bool

  var body: some View {
    // Ticks a whole number of minutes into the wait, when the words for it can change form.
    TimelineView(.periodic(from: session.waitingSince ?? .now, by: Text.shortestCountedWait)) {
      context in
      if namesAgent {
        Text("\(status(at: context.date)) · \(session.key.product.name)")
      } else {
        status(at: context.date)
      }
    }
  }

  private func status(at date: Date) -> Text {
    guard isCurrent else { return Text(session.status.pastDescription) }
    let status = Text(currentStatusOf: session, at: date)
    return session.status == .waiting ? status.foregroundStyle(.signalText) : status
  }
}

extension Text {
  /// The wait below which there is no unit to count it in.
  fileprivate static let shortestCountedWait: TimeInterval = 60

  fileprivate init(currentStatusOf session: SessionSummary, at date: Date) {
    self =
      switch session.status {
        case .working: Text("Working")
        case .waiting:
          if let start = session.waitingSince {
            if date < start + Self.shortestCountedWait {
              Text("Ready for less than a minute")
            } else {
              Text("Ready for \(Text(.currentDate, format: .waitingTime(since: start)))")
            }
          } else {
            Text("Ready for you")
          }
        case .idle: Text("Idle")
        case .interrupted: Text("Stopped")
      }
  }
}

extension FormatStyle where Self == SystemFormatStyle.DateOffset {
  /// How long ago `start` was, to the largest whole unit from minutes up.
  fileprivate static func waitingTime(since start: Date) -> Self {
    .offset(to: start, allowedFields: [.day, .hour, .minute], maxFieldCount: 1, sign: .never)
  }
}

#Preview("Current") {
  List(SampleData.sessions) { SessionRow(session: $0) }
}

#Preview("Last seen") {
  List(SampleData.sessions) { SessionRow(session: $0, isCurrent: false) }
}
