import Testing

@testable import PhoneIOCore

struct `Delivering a drafted instruction` {
  private let draft = InstructionDraft(text: "Use Postgres for the sessions table.")

  private func tap(_ delivery: inout InstructionDelivery) -> InstructionDelivery.Attempt? {
    delivery.begin()
  }

  private func begin(
    _ delivery: inout InstructionDelivery
  ) throws -> InstructionDelivery.Attempt {
    try #require(tap(&delivery))
  }

  @Test
  func `goes from sending through waiting to sent`() throws {
    var delivery = InstructionDelivery(of: draft)
    let attempt = try begin(&delivery)
    #expect(delivery.state == .sending)

    delivery.keepWaiting(for: attempt)
    #expect(delivery.state == .awaitingConfirmation)

    delivery.confirm()
    #expect(delivery.state == .sent)
  }

  @Test
  func `sends only once however often the person taps`() throws {
    var delivery = InstructionDelivery(of: draft)
    let attempt = try begin(&delivery)
    #expect(tap(&delivery) == nil)

    delivery.keepWaiting(for: attempt)
    #expect(tap(&delivery) == nil)

    delivery.confirm()
    #expect(tap(&delivery) == nil)
  }

  @Test
  func `lets the person try again after an attempt fails`() throws {
    var delivery = InstructionDelivery(of: draft)
    let attempt = try begin(&delivery)
    delivery.fail(attempt, because: .notAuthenticated)
    #expect(delivery.state == .notSent(.notAuthenticated))

    _ = try begin(&delivery)
    #expect(delivery.state == .sending)
  }

  @Test
  func `ignores late news of an attempt that has been given up on`() throws {
    var delivery = InstructionDelivery(of: draft)
    let first = try begin(&delivery)
    delivery.loseHelper()
    let second = try begin(&delivery)

    delivery.keepWaiting(for: first)
    delivery.fail(first, because: .unconfirmed)

    #expect(delivery.state == .sending)
    #expect(!delivery.isUnderWay(first))
    #expect(delivery.isUnderWay(second))
  }

  @Test
  func `gives up only on an attempt under way when the connection drops`() {
    var delivery = InstructionDelivery(of: draft)
    delivery.loseHelper()
    #expect(delivery.state == .ready)

    _ = delivery.begin()
    delivery.loseHelper()
    #expect(delivery.state == .notSent(.helperUnreachable))
  }

  @Test
  func `cannot say whether an instruction that had left the phone was sent`() throws {
    var delivery = InstructionDelivery(of: draft)
    let first = try begin(&delivery)
    delivery.handOver(first)
    delivery.loseHelper()
    #expect(delivery.state == .notSent(.unconfirmed))

    _ = try begin(&delivery)
    delivery.loseHelper()
    #expect(delivery.state == .notSent(.helperUnreachable))
  }

  @Test
  func `gives up on an attempt the helper turns down`() throws {
    var delivery = InstructionDelivery(of: draft)
    delivery.refuse()
    #expect(delivery.state == .ready)

    _ = try begin(&delivery)
    delivery.refuse()
    #expect(delivery.state == .notSent(.refused))
    #expect(delivery.state.allowsSending)
  }

  @Test
  func `believes a confirmation that arrives after giving up`() throws {
    var delivery = InstructionDelivery(of: draft)
    let attempt = try begin(&delivery)
    delivery.fail(attempt, because: .unconfirmed)
    delivery.confirm()
    #expect(delivery.state == .sent)

    delivery.fail(attempt, because: .unconfirmed)
    delivery.loseHelper()
    #expect(delivery.state == .sent)
  }
}
