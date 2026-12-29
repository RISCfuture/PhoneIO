import SwiftUI

/// Shows what an installation or removal would write, and asks whether to go ahead.
struct ApprovalSheet: View {
  @Environment(\.dismiss)
  private var dismiss

  let kind: PendingInstallation.Kind
  let diffs: [FileDiff]
  var isRevised = false
  let approve: () -> Void

  private var title: LocalizedStringResource {
    switch kind {
      case .install: "Install the mod and hooks in Claude Code and Codex?"
      case .uninstall: "Uninstall the mod and hooks from Claude Code and Codex?"
    }
  }

  private var effect: LocalizedStringResource {
    switch kind {
      case .install:
        "The Claude Code mod is copied into `~/.phoneio`, and these changes are made to your settings."
      case .uninstall:
        "PhoneIO stops hearing from your sessions. The Claude Code mod is deleted from `~/.phoneio`, and these changes are made to your settings."
    }
  }

  private var action: LocalizedStringResource {
    switch kind {
      case .install: "Install"
      case .uninstall: "Uninstall"
    }
  }

  var body: some View {
    SheetScaffold(
      title: title,
      explanation: effect,
      helpAnchor: .setUp,
      size: .document
    ) {
      VStack(alignment: .leading, spacing: Rhythm.part) {
        if isRevised {
          RevisionWarning()
        }
        if diffs.isEmpty {
          Text("No configuration files change.")
            .foregroundStyle(.secondary)
          Spacer()
        } else {
          ScrollView {
            VStack(alignment: .leading, spacing: Rhythm.part) {
              ForEach(diffs) { diff in
                DiffView(diff: diff)
              }
            }
          }
        }
      }
    } actions: {
      Button("Cancel", role: .cancel) { dismiss() }
        .keyboardShortcut(.cancelAction)
        .accessibilityIdentifier("cancelChangesButton")
      Button(role: kind == .uninstall ? .destructive : nil, action: approve) {
        ApprovalLabel(kind: kind, action: action)
      }
      .keyboardShortcut(kind == .install ? .defaultAction : nil)
      .accessibilityIdentifier("approveChangesButton")
    }
  }
}

/// The approval button’s title, in red when approving takes something away.
private struct ApprovalLabel: View {
  let kind: PendingInstallation.Kind
  let action: LocalizedStringResource

  var body: some View {
    switch kind {
      case .install: Text(action)
      case .uninstall: Text(action).foregroundStyle(.red)
    }
  }
}

/// Says that the changes on show are not the ones the person approved.
private struct RevisionWarning: View {
  var body: some View {
    GroupBox {
      Label {
        Text(
          "Your settings were edited while this was open, so nothing was written. These are the changes now."
        )
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("changesRevised")
      } icon: {
        Image(systemName: "exclamationmark.triangle")
          .foregroundStyle(.caution)
          .accessibilityHidden(true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

private struct DiffView: View {
  let diff: FileDiff

  var body: some View {
    GroupBox {
      ScrollView(.horizontal) {
        Text(diff.highlighted)
          .font(.body.monospaced())
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    } label: {
      Text(verbatim: diff.file.abbreviatedPath)
        .fontDesign(.monospaced)
    }
  }
}

extension FileDiff {
  /// The hunks, without the header that names the file or the newline that ends the diff.
  private var hunkLines: ArraySlice<Substring> {
    var lines = diff.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
      .drop { $0.hasPrefix("--- ") || $0.hasPrefix("+++ ") }
    if lines.last?.isEmpty == true { lines.removeLast() }
    return lines
  }

  /// The diff with the lines it adds and removes told apart by colour as well as by their marks.
  fileprivate var highlighted: AttributedString {
    hunkLines
      .map(Self.highlight)
      .reduce(into: AttributedString()) { text, line in
        if !text.characters.isEmpty { text += AttributedString("\n") }
        text += line
      }
  }
}

extension FileDiff {
  /// How strongly a changed line is tinted, which leaves its text at full contrast.
  private static let changeTint = 0.18

  private static func highlight(_ line: Substring) -> AttributedString {
    var highlighted = AttributedString(line)
    switch line.first {
      case "+": highlighted.backgroundColor = .green.opacity(changeTint)
      case "-": highlighted.backgroundColor = .red.opacity(changeTint)
      default: highlighted.foregroundColor = .secondary
    }
    return highlighted
  }
}

#Preview("Install") {
  ApprovalSheet(kind: .install, diffs: PreviewHelper.diffs) {}
}

#Preview("Edited meanwhile") {
  ApprovalSheet(kind: .install, diffs: PreviewHelper.diffs, isRevised: true) {}
}

#Preview("Nothing to rewrite") {
  ApprovalSheet(kind: .uninstall, diffs: []) {}
}
