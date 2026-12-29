import SwiftUI

/// Names the project the call is about, counts how long it has lasted, and says when it is muted
/// and why it has gone quiet.
struct CallHeader: View {
  let projectName: String?
  let connectedAt: Date?
  let isMuted: Bool
  var silence: CallSilence?

  var body: some View {
    VStack(spacing: Rhythm.line) {
      CallTitle(projectName: projectName)
      CallStatus(namesAgent: projectName != nil, connectedAt: connectedAt, isMuted: isMuted)
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .accessibilityIdentifier("call-status")
      if let silence {
        Text(silence.explanation)
          .font(.footnote)
          .foregroundStyle(.secondary)
          .transition(.opacity)
          .accessibilityIdentifier("call-silence")
      }
    }
    .animation(.default, value: silence)
    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    .multilineTextAlignment(.center)
    .padding()
    .frame(maxWidth: .infinity)
  }
}

/// The project’s name, or the agent’s when the call is about no project.
private struct CallTitle: View {
  let projectName: String?

  var body: some View {
    Group {
      if let projectName {
        Text(projectName)
          .accessibilityIdentifier("call-subject")
      } else {
        Text(verbatim: "PhoneIO")
      }
    }
    .font(.headline)
    .contentTransition(.opacity)
    .animation(.default, value: projectName)
    .accessibilityAddTraits(.isHeader)
  }
}

private struct CallStatus: View {
  /// Whether the line names the agent, which the title above otherwise does.
  let namesAgent: Bool
  let connectedAt: Date?
  let isMuted: Bool

  var body: some View {
    if let connectedAt {
      line(since: connectedAt)
        .monospacedDigit()
    } else if namesAgent {
      Text(verbatim: "PhoneIO")
    }
  }

  private func line(since start: Date) -> Text {
    let duration = Text(
      .currentDate,
      format: .stopwatch(startingAt: start, maxPrecision: .seconds(1))
    )
    let line = namesAgent ? Text("PhoneIO · \(duration)") : duration
    return isMuted ? Text("\(line) · Muted") : line
  }
}

#Preview("About a project") {
  CallHeader(projectName: "Website", connectedAt: .now - 42, isMuted: false)
}

extension CallSilence {
  fileprivate var explanation: LocalizedStringResource {
    switch self {
      case .working: "Checking with your Mac…"
      case .holding: "Holding the line in case the agent comes back…"
      case .reconnecting: "Reconnecting…"
    }
  }
}

#Preview("Holding the line") {
  CallHeader(projectName: "Website", connectedAt: .now - 42, isMuted: false, silence: .holding)
}

#Preview("Muted, no project") {
  CallHeader(projectName: nil, connectedAt: .now - 42, isMuted: true)
}
