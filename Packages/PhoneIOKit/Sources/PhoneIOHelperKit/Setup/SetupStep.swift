/// One step of the setup, in the order the person takes them.
public enum SetupStep: String, CaseIterable, Identifiable, Sendable {
  /// The mod and hooks that connect Claude Code and Codex.
  case agents

  case openAIKey

  /// The paired phone, registered for calls.
  case phone = "phonePaired"

  /// At least one shared folder.
  case projects

  public var id: Self { self }
}
