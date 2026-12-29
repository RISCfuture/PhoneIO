import Foundation
import Synchronization

/// Passes a value on to everyone watching it: what it is now, and then what it becomes each time
/// it changes.
final class Broadcast<Value: Sendable & Equatable>: Sendable {
  private let state: Mutex<State>

  init(_ value: Value) {
    state = Mutex(State(value: value))
  }

  func send(_ value: Value) {
    state.withLock { state in
      guard state.value != value else { return }
      state.value = value
      state.watchers.values.forEach { $0.yield(value) }
    }
  }

  func updates() -> AsyncStream<Value> {
    let id = UUID()
    let (stream, continuation) = AsyncStream.makeStream(
      of: Value.self,
      bufferingPolicy: .bufferingNewest(1)
    )
    continuation.onTermination = { [weak self] _ in self?.forget(id) }
    state.withLock { state in
      state.watchers[id] = continuation
      continuation.yield(state.value)
    }
    return stream
  }

  private func forget(_ id: UUID) {
    state.withLock { $0.watchers[id] = nil }
  }

  private struct State {
    var value: Value
    var watchers: [UUID: AsyncStream<Value>.Continuation] = [:]
  }
}
