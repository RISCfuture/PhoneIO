import Foundation
import PhoneIOCore
import Testing

@testable import PhoneIOHelperKit

struct `Judging a turn with a model` {
  private static let folder = "/tmp/phoneio-tests/Rocket"
  private static let turn = FinishedTurn(id: "turn-7", answer: "All tests pass.", endedAt: .now)

  private let transport = ScriptedTransport(
    reply: #"""
      {"status": "completed", "output": [{"type": "reasoning"}, {"type": "message", "content": [
        {"type": "output_text", "text": "{\"need\": \"blocked\"}"}]}]}
      """#
  )

  private func classifier(sharing projects: [String]) async throws -> OpenAITurnClassifier {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let settings = SettingsStore(paths: HelperPaths(directory: directory))
    try await settings.update { $0.projects = projects }
    return OpenAITurnClassifier(settings: settings, secrets: StubSecrets()) {
      try await transport.answer($0)
    }
  }

  @Test
  func `takes the verdict from the model’s structured reply`() async throws {
    let classifier = try await classifier(sharing: [Self.folder])

    #expect(await classifier.need(after: Self.turn, in: Self.folder) == .blocked)
  }

  @Test
  func `judges by closing words, sending nothing, for a folder not opted in`() async throws {
    let classifier = try await classifier(sharing: [])

    #expect(await classifier.need(after: Self.turn, in: Self.folder) == .done)
    #expect(await transport.requests.isEmpty)
  }
}

private actor ScriptedTransport {
  private(set) var requests: [URLRequest] = []
  private let reply: String

  init(reply: String) {
    self.reply = reply
  }

  func answer(_ request: URLRequest) throws -> (Data, URLResponse) {
    requests.append(request)
    let url = try #require(request.url)
    let response = try #require(
      HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
    )
    return (Data(reply.utf8), response)
  }
}

private struct StubSecrets: SecretStore {
  func read(_: Secret) -> String? { "test-key" }
  func write(_: String, for _: Secret) {}
  func remove(_: Secret) {}
}
