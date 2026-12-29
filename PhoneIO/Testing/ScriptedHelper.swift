import Foundation
import PhoneIOCore

/// A connection to a stand-in for the helper, which never leaves the app.
final class ScriptedHelper: LinkSocket {
  let route = LinkRoute.direct

  private let messages: AsyncStream<HelperMessage>
  private let outgoing: AsyncStream<HelperMessage>.Continuation
  private let respond: (PhoneMessage, ScriptedHelper) -> Void

  /// - Parameter respond: Called with each message from the phone and the connection to answer over.
  init(respond: @escaping (PhoneMessage, ScriptedHelper) -> Void) {
    self.respond = respond
    (messages, outgoing) = AsyncStream.makeStream()
  }

  /// Sends the phone a message, unless the connection is closed.
  func tell(_ message: HelperMessage) {
    outgoing.yield(message)
  }

  func open() {}

  func establish() {}

  func send(_ text: String) throws {
    respond(try PhoneLinkCoding.decode(PhoneMessage.self, from: text), self)
  }

  func receive() async throws -> String {
    for await message in messages { return try PhoneLinkCoding.encode(message) }
    throw URLError(.networkConnectionLost)
  }

  func ping(onAnswer: @escaping @MainActor () -> Void) {
    onAnswer()
  }

  func close() {
    outgoing.finish()
  }
}

/// A connection that can’t be made.
final class UnreachableHelper: LinkSocket {
  let route = LinkRoute.direct

  private let delay: Duration

  init(failingAfter delay: Duration) {
    self.delay = delay
  }

  func open() {}

  func establish() {}

  func send(_: String) async throws {
    try await Task.sleep(for: delay)
    throw URLError(.cannotConnectToHost)
  }

  func receive() throws -> String {
    throw URLError(.cannotConnectToHost)
  }

  func ping(onAnswer _: @escaping @MainActor () -> Void) {}
  func close() {}
}
