import PhoneIOHelperKit
import SwiftUI
import UniformTypeIdentifiers

/// The setup window: each step with how it stands, and one button to take it.
struct SetupView: View {
  private static let width: CGFloat = 560

  let model: HelperModel

  @State private var sharing: FolderSharing
  @State private var sheet: SetupSheet?
  @State private var isChoosingFolders = false
  private let windows = WindowOpener()

  var body: some View {
    @Bindable var setup = model.setup
    VStack(spacing: 0) {
      SetupMasthead(progress: setup.knownProgress, failure: model.serverFailure)
      Form {
        ForEach(SetupStep.allCases) { step in
          StepRow(
            step: step,
            status: .init(step, in: setup.progress),
            isNext: model.serverFailure == nil && step == setup.knownProgress?.next,
            followUp: step == .agents ? setup.notice : nil
          ) {
            take(step)
          } uninstall: {
            Task { await setup.prepareRemoval() }
          } dismissFollowUp: {
            setup.notice = nil
          }
        }
      }
      .formStyle(.grouped)
      .scrollDisabled(true)
      .fileImporter(
        isPresented: $isChoosingFolders,
        allowedContentTypes: [.folder],
        allowsMultipleSelection: true
      ) { result in
        share(result)
      }
      .sheet(item: $setup.pendingInstallation) { installation in
        ApprovalSheet(
          kind: installation.kind,
          diffs: installation.diffs,
          isRevised: installation.isRevised
        ) {
          Task { await setup.approve(installation) }
        }
      }
      SetupBar(model: setup)
        .folderSharing(sharing)
    }
    .frame(width: Self.width)
    .fixedSize(horizontal: false, vertical: true)
    .task { await setup.refresh() }
    .onChange(of: setup.isPairingRequested, initial: true) { showRequestedPairing() }
    .sheet(item: $sheet) { SetupSheetView(sheet: $0, model: setup) }
    .failureAlert(sheet == nil ? $setup.failure : .constant(nil))
  }

  init(model: HelperModel) {
    self.model = model
    _sharing = State(initialValue: FolderSharing(preferences: model.preferences))
  }

  private func showRequestedPairing() {
    guard model.setup.isPairingRequested else { return }
    model.setup.isPairingRequested = false
    sheet = .pairing
  }

  private func take(_ step: SetupStep) {
    switch step {
      case .agents: Task { await model.setup.prepareInstallation() }
      case .openAIKey: sheet = .openAIKey
      case .phone: sheet = .pairing
      case .projects:
        if model.setup.finished.contains(.projects) {
          windows.openSettings(.projects)
        } else {
          isChoosingFolders = true
        }
    }
  }

  private func share(_ result: Result<[URL], any Error>) {
    switch result {
      case .success(let folders): sharing.share(folders)
      case .failure(let error): model.setup.failure = Failure(error)
    }
  }
}

/// The sheets that take a step needing more than a click.
private enum SetupSheet: Identifiable {
  case openAIKey
  case pairing

  var id: Self { self }
}

private struct SetupSheetView: View {
  let sheet: SetupSheet
  let model: SetupModel

  var body: some View {
    switch sheet {
      case .openAIKey: OpenAIKeySheet(model: model)
      case .pairing: PairingSheet(model: model)
    }
  }
}

/// The app’s icon beside how far setup has come and what the helper is for.
private struct SetupMasthead: View {
  private static let iconSide: CGFloat = 56

  let progress: SetupProgress?
  let failure: Failure?

  var body: some View {
    HStack(spacing: Rhythm.part) {
      Image(nsImage: NSApplication.shared.applicationIconImage)
        .resizable()
        .frame(width: Self.iconSide, height: Self.iconSide)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: Rhythm.line) {
        SetupHeadline(progress: progress, isHelperStopped: failure != nil)
          .font(.title3.bold())
          .accessibilityAddTraits(.isHeader)
        if let failure {
          TroubleLabel(message: failure.reason)
        } else {
          Text(
            "Your iPhone rings when a coding session is ready for you and you’re away from your Mac."
          )
          .foregroundStyle(.secondary)
        }
      }
      .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
    }
    .padding([.horizontal, .top], Rhythm.margin)
  }
}

/// How far setup has come or, until that is known, that it is being checked. While the helper is
/// stopped and cannot say, that it is stopped.
private struct SetupHeadline: View {
  /// `nil` until the setup has been checked.
  let progress: SetupProgress?

  let isHelperStopped: Bool

  var body: some View {
    if isHelperStopped {
      Text("PhoneIO isn’t running")
    } else if let progress {
      if progress.isComplete {
        Text("PhoneIO is ready")
          .accessibilityIdentifier("setupComplete")
      } else {
        Text("\(progress.doneCount) of \(progress.stepCount) steps done")
      }
    } else {
      CheckingHeadline()
    }
  }
}

private struct CheckingHeadline: View {
  var body: some View {
    HStack(spacing: Rhythm.pair) {
      ProgressView()
        .controlSize(.small)
      Text("Checking your setup…")
    }
  }
}

/// Something wrong, told apart by a triangle in the caution color.
private struct TroubleLabel: View {
  let message: String

  var body: some View {
    Label {
      Text(verbatim: message)
    } icon: {
      Image(systemName: "exclamationmark.triangle")
        .foregroundStyle(.caution)
        .accessibilityHidden(true)
    }
  }
}

/// How one step stands.
private enum StepStatus {
  case toDo
  case underWay
  case done

  var label: LocalizedStringResource {
    switch self {
      case .toDo: "Not done"
      case .underWay: "Under way"
      case .done: "Done"
    }
  }

  var style: AnyShapeStyle {
    self == .done ? AnyShapeStyle(.signalText) : AnyShapeStyle(.secondary)
  }

  init(_ step: SetupStep, in progress: SetupProgress) {
    if progress.finished.contains(step) {
      self = .done
    } else {
      self = progress.underWay.contains(step) ? .underWay : .toDo
    }
  }

  func symbol(number: Int) -> String {
    switch self {
      case .toDo: "\(number).circle"
      case .underWay: "circle.dotted"
      case .done: "checkmark.circle.fill"
    }
  }
}

private struct StepRow: View {
  let step: SetupStep
  let status: StepStatus
  let isNext: Bool

  /// What the person still has to do about a step already taken.
  let followUp: LocalizedStringResource?

  let take: () -> Void
  let uninstall: () -> Void
  let dismissFollowUp: () -> Void

  private var detail: LocalizedStringResource {
    if let followUp { return followUp }
    return switch status {
      case .toDo: step.purpose
      case .underWay: step.progress ?? step.purpose
      case .done: step.result
    }
  }

  var body: some View {
    LabeledContent {
      if step == .agents, status == .done {
        ManageMenu(reinstall: take, uninstall: uninstall)
      } else if let action = status == .toDo ? step.action : step.revision {
        Button(action: take) { Text(action) }
          .keyboardShortcut(isNext ? .defaultAction : nil)
          .accessibilityIdentifier(step.buttonIdentifier)
      }
    } label: {
      Label {
        Text(step.title)
          .accessibilityValue(Text(status.label))
          .accessibilityIdentifier("stepStatus-\(step.rawValue)")
        Text(detail)
        if followUp != nil {
          HooksButtons(dismiss: dismissFollowUp)
        }
      } icon: {
        Image(systemName: status.symbol(number: step.number))
          .foregroundStyle(status.style)
      }
    }
  }
}

/// What can be done with the mod and hooks once they are installed.
private struct ManageMenu: View {
  let reinstall: () -> Void
  let uninstall: () -> Void

  var body: some View {
    Menu("Manage") {
      Button("Reinstall…", action: reinstall)
        .accessibilityIdentifier(SetupStep.agents.buttonIdentifier)
      Divider()
      Button("Uninstall…", role: .destructive, action: uninstall)
        .help("Take the mod and hooks out of Claude Code and Codex")
        .accessibilityIdentifier("uninstallButton")
    }
    .fixedSize()
    .accessibilityIdentifier("manageAgentsButton")
  }
}

/// Copies the command Codex asks for, or puts the reminder away.
private struct HooksButtons: View {
  private static let command = "/hooks"

  let dismiss: () -> Void

  var body: some View {
    HStack(spacing: Rhythm.pair) {
      Button("Copy /hooks") {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Self.command, forType: .string)
      }
      .accessibilityIdentifier("copyHooksButton")
      Button("Dismiss", action: dismiss)
        .accessibilityIdentifier("dismissHooksButton")
    }
    .controlSize(.small)
    .padding(.top, Rhythm.line)
  }
}

/// The bar along the bottom of the window.
private struct SetupBar: View {
  @Environment(\.dismissWindow)
  private var dismissWindow

  let model: SetupModel

  /// Whether there is known to be no step left to take.
  private var isDoneDefault: Bool {
    model.knownProgress.map { $0.next == nil } ?? false
  }

  var body: some View {
    HStack {
      HelpTopicLink(anchor: .setUp)
      Spacer()
      Button("Check Again") { Task { await model.refresh() } }
        .keyboardShortcut("r")
        .accessibilityIdentifier("refreshChecklistButton")
      Button("Done") { dismissWindow(id: HelperWindow.setup.rawValue) }
        .keyboardShortcut(isDoneDefault ? .defaultAction : nil)
        .accessibilityIdentifier("finishSetupButton")
    }
    .padding([.horizontal, .bottom], Rhythm.margin)
  }
}

#Preview("Checking") {
  SetupView(model: PreviewHelper.helperModel())
}

#Preview("Partly set up") {
  SetupView(model: PreviewHelper.helperModel(finished: [.agents, .openAIKey]))
}

#Preview("Just installed") {
  let model = PreviewHelper.helperModel(finished: [.agents])
  model.setup.notice = SetupModel.installedNotice
  return SetupView(model: model)
}

#Preview("Waiting for the iPhone") {
  SetupView(
    model: PreviewHelper.helperModel(
      finished: [.agents, .openAIKey],
      awaitsPhoneRegistration: true
    )
  )
}

#Preview("All set up") {
  SetupView(model: PreviewHelper.helperModel(finished: Set(SetupStep.allCases)))
}
