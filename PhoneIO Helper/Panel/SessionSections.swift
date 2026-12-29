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
      Section("Waiting for You") {
        ForEach(waiting) { SessionRow(model: model, session: $0) }
      }
    }
    if !others.isEmpty {
      Section {
        DisclosureGroup(isExpanded: $showsOthers) {
          ForEach(others) { SessionRow(model: model, session: $0) }
        } label: {
          Text("Other Sessions")
            .badge(others.count)
            .togglesOnClick($showsOthers)
        }
        .accessibilityIdentifier("otherSessions")
      }
    }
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
      case .waiting: "Waiting for You"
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
