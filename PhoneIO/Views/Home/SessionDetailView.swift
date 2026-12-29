import PhoneIOCore
import SwiftUI

/// Shows what a session is asking in full, and offers a call about it.
struct SessionDetailView: View {
  let key: SessionKey

  @Environment(AppModel.self)
  private var model

  var body: some View {
    if let session = model.sessions[key: key] {
      List {
        SessionSection(session: session, lastSeen: model.sessionsLastSeen)
        if let ask = session.ask {
          AskSections(ask: ask)
        } else if let turn = session.finishedTurn {
          LastMessageSection(answer: turn.answer)
        }
      }
      .navigationTitle(session.projectName)
      .navigationSubtitle(session.key.product.name)
      .navigationBarTitleDisplayMode(.inline)
      .callBar(title: "Call About This", subject: key)
    } else {
      ContentUnavailableView("Session Ended", systemImage: "terminal")
    }
  }
}

/// What the session is doing and where on the Mac it works.
private struct SessionSection: View {
  let session: SessionSummary
  let lastSeen: LastSeen?

  private var hasNoMessage: Bool { session.ask == nil && session.finishedTurn == nil }

  var body: some View {
    Section {
      LabeledContent("Status") {
        SessionStatusValue(session: session, isCurrent: lastSeen == nil)
      }
      if let lastSeen {
        LabeledContent("Last Seen", value: lastSeen.time)
          .accessibilityIdentifier("session-last-seen")
      }
      LabeledContent("Folder") { FolderText(path: session.workingDirectory) }
    } header: {
      Text("Session")
    } footer: {
      if hasNoMessage { NoMessageText(status: session.status, isCurrent: lastSeen == nil) }
    }
  }
}

private struct SessionStatusValue: View {
  let session: SessionSummary
  let isCurrent: Bool

  var body: some View {
    Group {
      if isCurrent {
        SessionStatusLabel(session: session)
      } else {
        Text(session.status.pastDescription)
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("session-status")
  }
}

private struct FolderText: View {
  let path: String

  /// The path with the Mac’s home folder written as `~`.
  private var abbreviatedPath: String {
    path.replacing(/^\/Users\/[^\/]+/, with: "~")
  }

  var body: some View {
    Text(abbreviatedPath)
      .font(.footnote.monospaced())
      .multilineTextAlignment(.trailing)
      .textSelection(.enabled)
      .accessibilityIdentifier("session-folder")
  }
}

/// The questions a session is paused on, each with its choices.
private struct AskSections: View {
  let ask: PendingAsk

  var body: some View {
    ForEach(ask.questions, id: \.question) { question in
      Section {
        AskQuestionRow(question: question)
      } header: {
        Text(question.header)
      } footer: {
        AskFooter(
          allowsSeveral: question.allowsSeveral,
          saysHowToAnswer: question.question == ask.questions.last?.question
        )
      }
    }
  }
}

/// A question and its choices in one row, so that no choice looks like something to tap.
private struct AskQuestionRow: View {
  let question: PendingAsk.Question

  var body: some View {
    VStack(alignment: .leading, spacing: Rhythm.part) {
      Text(question.question)
        .textSelection(.enabled)
        .accessibilityIdentifier("session-message")
      ForEach(question.options, id: \.label) { AskOptionLine(option: $0) }
    }
  }
}

private struct AskOptionLine: View {
  let option: PendingAsk.Option

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: Rhythm.pair) {
      Text(verbatim: "•")
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: Rhythm.line) {
        Text(option.label)
        if let explanation = option.explanation {
          Text(explanation)
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
      }
      .fixedSize(horizontal: false, vertical: true)
    }
    .accessibilityElement(children: .combine)
  }
}

private struct AskFooter: View {
  let allowsSeveral: Bool
  let saysHowToAnswer: Bool

  var body: some View {
    VStack(alignment: .leading) {
      if allowsSeveral { Text("More than one answer is allowed.") }
      if saysHowToAnswer { Text("Call to answer, or answer on your Mac.") }
    }
  }
}

private struct LastMessageSection: View {
  let answer: String

  var body: some View {
    Section("Last Message") {
      Text(AgentMarkdown.styled(answer))
        .textSelection(.enabled)
        .accessibilityIdentifier("session-message")
    }
  }
}

/// Says why there is nothing from the session to read.
private struct NoMessageText: View {
  let status: SessionStatus

  /// Whether the Mac still vouches for the status.
  let isCurrent: Bool

  var body: some View {
    switch status {
      case .working:
        isCurrent
          ? Text("The session is working. Its message appears here once it’s waiting for you.")
          : Text("The session was working and had left no message.")
      case .waiting, .idle:
        isCurrent
          ? Text("Nothing is waiting for your answer.")
          : Text("Nothing was waiting for your answer.")
      case .interrupted:
        isCurrent
          ? Text("It only accepts a prompt typed at your Mac.")
          : Text("It only accepted a prompt typed at your Mac.")
    }
  }
}

#Preview("Waiting") {
  SessionDetailPreview(session: SampleData.waiting)
}

#Preview("Multiple choice") {
  SessionDetailPreview(session: SampleData.waitingOnChoice)
}

#Preview("Working") {
  SessionDetailPreview(session: SampleData.working)
}

#Preview("Stopped") {
  SessionDetailPreview(session: SampleData.interrupted)
}

#Preview("Mac lost") {
  SessionDetailPreview(session: SampleData.waiting, model: PreviewHelper.model(mac: .lost))
}

#Preview("Working, Mac lost") {
  SessionDetailPreview(session: SampleData.working, model: PreviewHelper.model(mac: .lost))
}

private struct SessionDetailPreview: View {
  let session: SessionSummary
  var model = PreviewHelper.model()

  var body: some View {
    NavigationStack { SessionDetailView(key: session.key) }
      .environment(model)
  }
}
