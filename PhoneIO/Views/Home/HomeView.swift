import PhoneIOCore
import SwiftUI

/// Shows the paired Mac and its agent sessions, and lets the person call the agent.
struct HomeView: View {
  @Environment(AppModel.self)
  private var model
  @Environment(\.scenePhase)
  private var scenePhase
  @State private var isShowingSettings = false

  var body: some View {
    NavigationStack {
      SessionList { isShowingSettings = true }
        .navigationTitle("PhoneIO")
        .navigationSubtitle(model.link.state.summary(mac: model.pairing?.displayName ?? ""))
        .navigationDestination(for: SessionKey.self) { SessionDetailView(key: $0) }
        .toolbar {
          Button("Settings", systemImage: "gearshape") { isShowingSettings = true }
            .accessibilityIdentifier("settings")
        }
        .callBar(title: "Call the Agent")
    }
    .sheet(isPresented: $isShowingSettings) { SettingsView() }
    .onChange(of: model.needsAttention) { _, needsAttention in
      if needsAttention { isShowingSettings = false }
    }
    .onChange(of: scenePhase) { Task { await model.checkPermissions() } }
    .asksAboutCrashReports()
    .task { await model.askForPermissions() }
  }
}

private struct SessionList: View {
  let showSettings: () -> Void

  @Environment(AppModel.self)
  private var model

  private var hasNoSessions: Bool {
    model.sessions.isEmpty && model.sessionsLastSeen == nil && model.link.state == .connected
  }

  var body: some View {
    List {
      ForEach(model.notices) { notice in
        Section { NoticeRows(notice: notice, showPairedMac: showSettings) }
      }
      UnsentInstructionsSection()
      if let lastSeen = model.sessionsLastSeen {
        LastSeenSection(sessions: model.sessions, lastSeen: lastSeen)
      } else {
        CurrentSessionSections(sessions: model.sessions)
      }
      // Below notices the empty state takes a row of its own, so that it never covers them.
      if hasNoSessions, !model.notices.isEmpty {
        NoSessionsView()
          .listRowBackground(Color.clear)
      }
    }
    .overlay {
      if hasNoSessions, model.notices.isEmpty { NoSessionsView() }
    }
    .refreshable { await model.refresh() }
    .accessibilityIdentifier("session-list")
  }
}

private struct CurrentSessionSections: View {
  let sessions: [SessionSummary]

  var body: some View {
    if !sessions.waiting.isEmpty {
      Section("Waiting for You") { SessionRows(sessions: sessions.waiting) }
    }
    if !sessions.notWaiting.isEmpty {
      Section("Other Sessions") { SessionRows(sessions: sessions.notWaiting) }
    }
  }
}

/// The sessions as the Mac last reported them before it dropped out of reach.
private struct LastSeenSection: View {
  let sessions: [SessionSummary]
  let lastSeen: LastSeen

  var body: some View {
    if !sessions.isEmpty {
      Section {
        SessionRows(sessions: sessions.waiting + sessions.notWaiting, areCurrent: false)
      } header: {
        Text(lastSeen.heading)
          .accessibilityIdentifier("last-seen")
      }
    }
  }
}

private struct SessionRows: View {
  let sessions: [SessionSummary]
  var areCurrent = true

  var body: some View {
    ForEach(sessions) { session in
      NavigationLink(value: session.key) { SessionRow(session: session, isCurrent: areCurrent) }
        .accessibilityIdentifier("session-\(session.projectName)")
    }
  }
}

private struct NoSessionsView: View {
  var body: some View {
    ContentUnavailableView("No Sessions", systemImage: "terminal")
  }
}

#Preview("Sessions") {
  HomeView()
    .environment(PreviewHelper.model())
}

#Preview("No sessions") {
  HomeView()
    .environment(PreviewHelper.model(sessions: .none))
}

#Preview("Mac not reachable") {
  HomeView()
    .environment(PreviewHelper.model(mac: .unreachable))
}

#Preview("Mac lost") {
  HomeView()
    .environment(PreviewHelper.model(mac: .lost))
}

#Preview("Permissions denied") {
  HomeView()
    .environment(
      PreviewHelper.model(
        .init(mac: .connected, isMicrophoneDenied: true, areNotificationsDenied: true)
      )
    )
}
