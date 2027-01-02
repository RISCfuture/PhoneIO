import ArgumentParser
import PhoneIOHelperKit

struct Leaving: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract:
      "Says you’re leaving the Mac, so the phone rings as soon as a session is ready for you."
  )

  func run() async throws {
    print(try await HelperClient().setLeaving(true))
  }
}

struct Back: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Says you’re back at the Mac, so the phone rings only after you’ve been away a while."
  )

  func run() async throws {
    print(try await HelperClient().setLeaving(false))
  }
}
