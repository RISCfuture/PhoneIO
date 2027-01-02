import PhoneIOCore
import PhoneIOHelperKit
import SwiftUI

/// The sessions the helper watches: those waiting for the person first, the rest folded away.
struct SessionSections: View {
  static let showsOthersKey = "showsOtherSessions"

  let model: HelperModel

  @AppStorage(Self.showsOthersKey, store: LaunchEnvironment.defaults)
  private var showsOthers = false

  /// The longest waiting first, which is the order a call takes them in.
  private var waiting: [SessionSummary] {
    model.waitingSessions.sorted {
      ($0.waitingSince ?? .distantFuture) < ($1.waitingSince ?? .distantFuture)
    }
  }

  private var others: [SessionSummary] { model.sessions.filter { $0.status != .waiting } }

  var body: some View {
    if model.sessions.isEmpty {
      Section {
        Text("No sessions")
          .foregroundStyle(.secondary)
      }
    }
    if !waiting.isEmpty {
      Section("Ready for You") {
        ForEach(waiting) { SessionRow(model: model, session: $0) }
      }
    }
    if !others.isEmpty {
      Section {
        if showsOthers {
          ForEach(others) { SessionRow(model: model, session: $0) }
        }
      } header: {
        OtherSessionsHeader(count: others.count, isExpanded: $showsOthers)
      }
    }
  }
}

/// The heading over the sessions that aren't waiting, which folds and unfolds them.
private struct OtherSessionsHeader: View {
  let count: Int

  @Binding var isExpanded: Bool

  var body: some View {
    Button {
      withAnimation { isExpanded.toggle() }
    } label: {
      HStack {
        Text("Other Sessions")
        Spacer()
        Text(count, format: .number)
          .monospacedDigit()
        Image(systemName: "chevron.right")
          .rotationEffect(isExpanded ? .degrees(90) : .zero)
          .accessibilityHidden(true)
      }
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityValue(isExpanded ? Text("Expanded") : Text("Collapsed"))
    .accessibilityIdentifier("otherSessions")
  }
}

extension View {
  /// Lets a click anywhere on a disclosure group's label open and close it, as its triangle does.
  func togglesOnClick(_ isExpanded: Binding<Bool>) -> some View {
    frame(maxWidth: .infinity, alignment: .leading)
      .contentShape(.rect)
      .onTapGesture { withAnimation { isExpanded.wrappedValue.toggle() } }
  }
}

extension SessionSummary {
  /// When the session began waiting for the person, if it is waiting.
  var waitingSince: Date? { status == .waiting ? finishedTurn?.endedAt : nil }
}

extension AgentProduct {
  /// The product's name, which is the same in every language.
  var name: String {
    switch self {
      case .claudeCode: "Claude Code"
      case .codex: "Codex"
    }
  }
}

extension SessionStatus {
  var name: LocalizedStringResource {
    switch self {
      case .working: "Working"
      case .waiting: "Ready for You"
      case .idle: "Idle"
      case .interrupted: "Stopped"
    }
  }
}

#Preview("Sessions") {
  Form {
    SessionSections(model: PreviewHelper.helperModel())
  }
  .formStyle(.grouped)
}
