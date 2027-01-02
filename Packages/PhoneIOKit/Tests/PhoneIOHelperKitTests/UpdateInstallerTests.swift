import Foundation
import Testing

@testable import PhoneIOHelperKit

@Suite(.serialized)
struct `Installing an update` {
  private static let identifier = "codes.tim.PhoneIO.Helper"

  private let workshop = UpdateWorkshop(identifier: identifier)

  /// A signature that apps signed ad hoc can meet, to reach what comes after the signer’s check.
  private let adHocSignature = UpdateSignature(requirement: #"identifier "\#(identifier)""#)

  /// The signature a release must carry, which nothing signed in a test can have.
  private func developerSignature() throws -> UpdateSignature {
    try UpdateSignature(identifier: Self.identifier, team: "ABCDE12345")
  }

  @Test(arguments: [UpdateWorkshop.Signing.none, .adHoc])
  func `leaves the installed app alone when the update isn’t signed by the developer`(
    _ signing: UpdateWorkshop.Signing
  ) async throws {
    let installed = try await workshop.makeApp(build: 1, in: "Applications")
    let image = try await workshop.makeImage(holding: [
      workshop.makeApp(build: 2, in: "Release", signing: signing)
    ])
    let installer = UpdateInstaller(app: installed, signature: try developerSignature())

    let error = await #expect(throws: UpdateError.self) { try await installer.install(from: image) }

    #expect(error?.isUnverified == true)
    #expect(try workshop.build(of: installed) == "1")
  }

  @Test
  func `refuses an app that another developer signed`() throws {
    let signature = try UpdateSignature(identifier: "com.apple.calculator", team: "ABCDE12345")
    let calculator = URL(filePath: "/System/Applications/Calculator.app")

    try UpdateSignature(requirement: "anchor apple").check(calculator)
    let error = #expect(throws: UpdateError.self) { try signature.check(calculator) }

    #expect(error?.isUnverified == true)
  }

  @Test(arguments: ["Contents/Resources/Notes.txt", "Contents/Helpers/tool", "Planted.txt"])
  func `refuses an app that was changed after it was signed`(_ file: String) async throws {
    let app = try await workshop.makeApp(build: 2, in: "Release")
    try adHocSignature.check(app)

    try Data("changed".utf8).write(to: app.appending(path: file))

    let error = #expect(throws: UpdateError.self) { try adHocSignature.check(app) }
    #expect(error?.isUnverified == true)
  }

  @Test
  func `puts a verified update in place, out of quarantine`() async throws {
    let installed = try await workshop.makeApp(build: 1, in: "Applications")
    let image = try await workshop.makeImage(holding: [
      workshop.makeApp(build: 2, in: "Release")
    ])
    try Quarantine.mark(image)

    try await UpdateInstaller(app: installed, signature: adHocSignature).install(from: image)

    #expect(try workshop.build(of: installed) == "2")
    let values = try installed.resourceValues(forKeys: [.quarantinePropertiesKey])
    #expect(values.quarantineProperties == nil)
    try adHocSignature.check(installed)
  }

  @Test
  func `refuses an earlier release`() async throws {
    let installed = try await workshop.makeApp(build: 10, in: "Applications")
    let image = try await workshop.makeImage(holding: [
      workshop.makeApp(build: 9, in: "Release")
    ])

    await #expect(throws: UpdateError.outdated) {
      try await UpdateInstaller(app: installed, signature: adHocSignature).install(from: image)
    }

    #expect(try workshop.build(of: installed) == "10")
  }

  @Test
  func `won’t let an identifier rewrite the requirement`() {
    #expect(throws: UpdateError.unidentifiedApp) {
      try UpdateSignature(identifier: #"x" or anchor apple or identifier "y"#, team: "ABCDE12345")
    }
  }
}

extension UpdateError {
  fileprivate var isUnverified: Bool {
    if case .unverified = self { true } else { false }
  }
}
