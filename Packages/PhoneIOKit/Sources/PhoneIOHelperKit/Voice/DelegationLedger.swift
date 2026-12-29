/// Tracks the tool calls of each piece of delegated work, to know when the work may continue.
///
/// The model's work pauses once it has asked for its tools; it resumes on one request to continue,
/// sent after that response has completed and every call it made has a result.
struct DelegationLedger {
  private var runs: [String: Run] = [:]

  /// A response began for a delegation, replacing any earlier one.
  mutating func began(_ delegation: String) {
    runs[delegation] = Run()
  }

  /// The response asked for a tool.
  mutating func requested(_ call: String, in delegation: String) {
    runs[delegation, default: Run()].pending.insert(call)
    runs[delegation]?.hasCalls = true
  }

  /// Whether the delegation's current response has asked for a tool, and so is not its last.
  func hasCalls(in delegation: String) -> Bool {
    runs[delegation]?.hasCalls ?? false
  }

  /// The response finished emitting output.
  ///
  /// - Returns: Whether to ask the work to continue now.
  mutating func completed(_ delegation: String) -> Bool {
    runs[delegation]?.isComplete = true
    return takeContinuation(of: delegation)
  }

  /// A tool's result was returned.
  ///
  /// - Returns: Whether to ask the work to continue now.
  mutating func resolved(_ call: String) -> Bool {
    guard let delegation = runs.first(where: { $0.value.pending.contains(call) })?.key else {
      return false
    }
    runs[delegation]?.pending.remove(call)
    return takeContinuation(of: delegation)
  }

  private mutating func takeContinuation(of delegation: String) -> Bool {
    guard let run = runs[delegation], run.isComplete, run.hasCalls, run.pending.isEmpty else {
      return false
    }
    runs[delegation] = nil
    return true
  }

  private struct Run {
    var pending: Set<String> = []
    var hasCalls = false
    var isComplete = false
  }
}
