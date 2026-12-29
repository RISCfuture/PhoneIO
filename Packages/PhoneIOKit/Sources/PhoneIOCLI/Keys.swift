import ArgumentParser
import Foundation
import PhoneIOHelperKit

struct Keys: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Hands the helper the keys it keeps in the Keychain.",
    subcommands: [OpenAI.self, Push.self]
  )
}

extension Keys {
  struct OpenAI: AsyncParsableCommand {
    private static let variable = "OPENAI_API_KEY"

    static let configuration = CommandConfiguration(
      commandName: "openai",
      abstract: "Stores the OpenAI API key that pays for calls.",
      discussion: "Without --env-file, the key is read from standard input."
    )

    @Option(help: "A file that sets OPENAI_API_KEY.", completion: .file())
    var envFile: String?

    func run() async throws {
      try await HelperClient().store(try key(), as: .openAIKey)
      print(String(localized: "The helper stored the OpenAI key in the Keychain."))
    }

    private func key() throws -> String {
      let key = try envFile.map(value(inEnvFile:)) ?? readLine(strippingNewline: true) ?? ""
      guard !key.isEmpty else {
        throw ValidationError(String(localized: "No OpenAI key was given."))
      }
      return key
    }

    private func value(inEnvFile path: String) throws -> String {
      let prefix = "\(Self.variable)="
      let lines = try String(contentsOf: URL(filePath: path), encoding: .utf8).split(
        separator: "\n"
      )
      guard let line = lines.first(where: { $0.hasPrefix(prefix) }) else {
        throw ValidationError(String(localized: "The file doesn’t set \(Self.variable)."))
      }
      return line.dropFirst(prefix.count).trimmingCharacters(in: .init(charactersIn: "\"' "))
    }
  }

  struct Push: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
      abstract: "Stores the APNs key that lets the helper ring the phone."
    )

    @Option(
      help: "The .p8 key file from the Apple Developer site.",
      completion: .file(extensions: ["p8"])
    )
    var keyFile: String

    @Option(help: "The key’s 10-character identifier.")
    var keyID: String

    @Option(help: "The Apple Developer team that owns the key.")
    var teamID: String

    @Option(help: "The phone app’s bundle identifier.")
    var appID = "codes.tim.PhoneIO"

    @Flag(help: "The phone app is signed for distribution, not development.")
    var production = false

    func run() async throws {
      let client = HelperClient()
      try await client.store(
        try String(contentsOf: URL(filePath: keyFile), encoding: .utf8),
        as: .pushKey
      )
      try await client.configurePush(
        .init(
          keyIdentifier: keyID,
          teamIdentifier: teamID,
          appIdentifier: appID,
          isProduction: production
        )
      )
      print(String(localized: "The helper stored the push key in the Keychain."))
    }
  }
}
