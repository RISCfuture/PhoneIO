import Foundation
import Testing

@testable import PhoneIOCore

struct `Holding instructions until a session takes them` {
  private let call = CallID()
  private let plain = InstructionDraft(text: "Use Postgres.")
  private let risky = InstructionDraft(text: "Push main to republish the website.")

  @Test
  func `offers a draft once its call is over, and not while the call shows it`() {
    var unsent = UnsentInstructions()
    unsent.take(plain, in: call, for: nil)

    #expect(unsent.leftovers(besides: call).isEmpty)
    #expect(unsent.leftovers(besides: nil).map(\.draft) == [plain])
  }

  @Test
  func `sends again what the person said to send, but never a remembered tap that takes Face ID`() {
    var unsent = UnsentInstructions()
    unsent.take(plain, in: call, for: nil)
    unsent.take(risky, in: CallID(), for: nil)

    unsent.markSending(plain.id)
    unsent.markSending(risky.id)

    #expect(unsent.toResend.map(\.draft) == [plain])
  }

  @Test
  func `keeps what the person said to send when they end the call, and drops the rest`() {
    var unsent = UnsentInstructions()
    unsent.take(plain, in: call, for: nil)
    unsent.abandon(call: call)
    #expect(unsent.all.isEmpty)

    unsent.take(plain, in: call, for: nil)
    unsent.markSending(plain.id)
    unsent.abandon(call: call)
    #expect(unsent.toResend.map(\.draft) == [plain])
  }

  @Test
  func `stops offering an instruction the helper would no longer send`() {
    var unsent = UnsentInstructions()
    let old = Date.now - UnsentInstructions.shelfLife

    unsent.take(plain, in: call, for: nil, at: old)

    #expect(unsent.leftovers(besides: nil).isEmpty)
  }

  @Test
  func `purges an instruction once it is due, without waiting for another draft`() {
    var unsent = UnsentInstructions()
    let drafted = Date.now
    unsent.take(plain, in: call, for: nil, at: drafted)
    unsent.take(risky, in: CallID(), for: nil, at: drafted + 60)

    unsent.purgeExpired(at: drafted + UnsentInstructions.shelfLife)

    #expect(unsent.all.map(\.draft) == [risky])
    #expect(unsent.nextExpiry == drafted + 60 + UnsentInstructions.shelfLife)
  }
}
