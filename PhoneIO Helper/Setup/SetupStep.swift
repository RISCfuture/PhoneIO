import Foundation
import PhoneIOHelperKit

extension SetupStep {
  /// The step’s place in the order, counting from one.
  var number: Int { (Self.allCases.firstIndex(of: self) ?? 0) + 1 }

  var title: LocalizedStringResource {
    switch self {
      case .agents: "Connect Claude Code and Codex"
      case .openAIKey: "Add an OpenAI API key"
      case .phone: "Pair your iPhone"
      case .projects: "Share a project folder"
    }
  }

  /// What the step is for.
  var purpose: LocalizedStringResource {
    switch self {
      case .agents: "A mod and hooks tell PhoneIO when a session is ready for you."
      case .openAIKey: "OpenAI provides the voice on calls and bills them to this key."
      case .phone: "Scan a code with your iPhone to link it to this Mac."
      case .projects: "PhoneIO calls only about sessions in folders you share."
    }
  }

  /// How things stand once the step is done.
  var result: LocalizedStringResource {
    switch self {
      case .agents: "New sessions report to PhoneIO."
      case .openAIKey: "Stored in your Keychain."
      case .phone: "Paired and ready to ring."
      case .projects: "Change the folders in Settings at any time."
    }
  }

  /// How things stand while the step is begun and not done, where it can be left that way.
  var progress: LocalizedStringResource? {
    switch self {
      case .phone: "Paired. Open PhoneIO on your iPhone to finish setting up calls."
      case .agents, .openAIKey, .projects: nil
    }
  }

  /// The button that takes the step.
  var action: LocalizedStringResource {
    switch self {
      case .agents: "Install…"
      case .openAIKey: "Add Key…"
      case .phone: "Pair…"
      case .projects: "Choose Folder…"
    }
  }

  /// The button that goes back to a step already taken, where one button does.
  var revision: LocalizedStringResource? {
    switch self {
      case .openAIKey: "Replace…"
      case .agents: nil
      case .phone: "Manage…"
      case .projects: "Show Folders…"
    }
  }

  var buttonIdentifier: String {
    self == .agents ? "installButton" : "fixButton-\(rawValue)"
  }
}
