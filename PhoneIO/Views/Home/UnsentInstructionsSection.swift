import PhoneIOCore
import SwiftUI

/// Offers the instructions drafted in calls that ended before a session took them.
struct UnsentInstructionsSection: View {
  @Environment(AppModel.self)
  private var model

  var body: some View {
    let leftovers = model.calls.leftovers
    if !leftovers.isEmpty {
      Section("Unsent Instructions") {
        ForEach(leftovers) { instruction in
          UnsentInstructionRow(
            instruction: instruction,
            project: model.sessions.first { $0.key == instruction.session }?.projectName,
            canReachMac: model.link.state == .connected,
            send: { Task { await model.calls.sendLeftover(instruction) } },
            discard: { model.calls.discard(instruction) }
          )
        }
      }
    }
  }
}

struct UnsentInstructionRow: View {
  let instruction: UnsentInstruction
  let project: String?
  let canReachMac: Bool
  let send: () -> Void
  let discard: () -> Void

  private var isOnItsWay: Bool { instruction.standing == .sending }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if let project {
        Text(project)
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }
      Text(instruction.draft.text)
      if let risk = instruction.draft.risk { RiskLine(risk: risk) }
      UnsentStanding(instruction: instruction, canReachMac: canReachMac)
      HStack {
        Button("Send", action: send)
          .buttonStyle(.borderedProminent)
          .disabled(isOnItsWay || (instruction.draft.needsTap && !canReachMac))
          .accessibilityIdentifier("send-unsent")
        Button("Discard", role: .destructive, action: discard)
          .buttonStyle(.bordered)
          .accessibilityIdentifier("discard-unsent")
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("unsent-instruction")
  }
}

/// Says what is keeping the instruction, when something is.
private struct UnsentStanding: View {
  let instruction: UnsentInstruction
  let canReachMac: Bool

  var body: some View {
    Group {
      switch instruction.standing {
        case .sending:
          Text(canReachMac ? "Sending…" : "Sends when your Mac is back in reach.")
        case .refused:
          Text("The session didn’t take it. It may have moved on.")
        case .waiting:
          if instruction.draft.needsTap, !canReachMac {
            Text("Your Mac has to be in reach to send this one.")
          }
      }
    }
    .font(.footnote)
    .foregroundStyle(.secondary)
  }
}

#Preview("Left over from a call") {
  List {
    Section("Unsent Instructions") {
      UnsentInstructionRow(
        instruction: SampleData.unsentInstruction,
        project: "Rocket",
        canReachMac: true,
        send: {},
        discard: {}
      )
    }
  }
}

#Preview("Waiting for the Mac") {
  List {
    UnsentInstructionRow(
      instruction: SampleData.unsentRiskyInstruction,
      project: nil,
      canReachMac: false,
      send: {},
      discard: {}
    )
  }
}
