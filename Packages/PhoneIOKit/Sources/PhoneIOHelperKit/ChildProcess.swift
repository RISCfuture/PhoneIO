import Foundation

/// Runs a command to completion and collects what it printed.
enum ChildProcess {
  /// - Parameters:
  ///   - environment: Variables added to the helper's own for the command.
  ///   - capturesErrors: Whether standard error is collected along with standard output.
  ///   - timeout: How long the command may run before it is terminated.
  static func run(
    _ executable: URL,
    arguments: [String],
    workingDirectory: URL? = nil,
    environment: [String: String] = [:],
    capturesErrors: Bool = true,
    timeout: Duration? = nil
  ) async throws -> Output {
    let capture = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    FileManager.default.createFile(atPath: capture.path, contents: nil)
    defer { try? FileManager.default.removeItem(at: capture) }

    let process = Process()
    let output = try FileHandle(forWritingTo: capture)
    process.executableURL = executable
    process.arguments = arguments
    process.currentDirectoryURL = workingDirectory
    process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, added in
      added
    }
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = output
    process.standardError = capturesErrors ? output : FileHandle.nullDevice

    let deadline = timeout.map { limit in
      Task {
        try? await Task.sleep(for: limit)
        if !Task.isCancelled { process.terminate() }
      }
    }
    defer { deadline?.cancel() }
    let status = try await exitStatus(of: process)
    try output.close()
    return .init(status: status, text: try String(contentsOf: capture, encoding: .utf8))
  }

  private static func exitStatus(of process: Process) async throws -> Int32 {
    try await withCheckedThrowingContinuation { continuation in
      process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
      do {
        try process.run()
      } catch {
        process.terminationHandler = nil
        continuation.resume(throwing: error)
      }
    }
  }

  struct Output: Sendable {
    let status: Int32

    /// What the command printed.
    let text: String
  }
}
