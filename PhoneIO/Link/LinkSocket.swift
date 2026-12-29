import Foundation
import PhoneIOCore

/// How a connection reaches the helper.
enum LinkRoute {
  /// Straight to the Mac, as through Tailscale.
  case direct

  /// Through a relay, which carries what the two say without being able to read it.
  case relay
}

/// A text-message connection to a helper.
protocol LinkSocket: AnyObject {
  /// How the connection reaches the helper; settled once ``establish()`` returns.
  var route: LinkRoute { get }

  func open()

  /// Waits until the helper is at the other end.
  func establish() async throws

  func send(_ text: String) async throws

  /// Waits for the next message.
  func receive() async throws -> String

  /// Asks the other end for a sign of life.
  ///
  /// - Parameter onAnswer: Called once it answers, and not at all if it never does.
  func ping(onAnswer: @escaping @MainActor () -> Void)

  func close()
}

/// A connection straight to the helper on a paired Mac.
final class HelperSocket: LinkSocket {
  let route = LinkRoute.direct

  private let task: URLSessionWebSocketTask

  /// - Parameters:
  ///   - endpoint: The address of the helper's phone link.
  ///   - token: The pairing token the helper lets in.
  init(to endpoint: URL, token: String) {
    var request = URLRequest(url: endpoint)
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    task = URLSession.shared.webSocketTask(with: request)
  }

  func open() {
    task.resume()
  }

  func establish() async throws {
    guard await task.isAnsweringPing() else { throw URLError(.cannotConnectToHost) }
  }

  func send(_ text: String) async throws {
    try await task.send(.string(text))
  }

  func receive() async throws -> String {
    while true {
      if case .string(let text) = try await task.receive() { return text }
    }
  }

  func ping(onAnswer: @escaping @MainActor () -> Void) {
    task.sendPing { error in
      if error == nil { Task { @MainActor in onAnswer() } }
    }
  }

  func close() {
    task.cancel(with: .goingAway, reason: nil)
  }
}
