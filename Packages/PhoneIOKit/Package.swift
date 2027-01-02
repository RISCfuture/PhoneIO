// swift-tools-version: 6.4

import PackageDescription

let swiftSettings: [SwiftSetting] = [
  .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
  .enableUpcomingFeature("InferIsolatedConformances"),
  .enableUpcomingFeature("ImmutableWeakCaptures"),
  .enableUpcomingFeature("MemberImportVisibility"),
  .enableUpcomingFeature("ExistentialAny"),
  .enableUpcomingFeature("InternalImportsByDefault"),
  .strictMemorySafety()
]

let relayProducts: [Product] = [
  .executable(name: "phoneio-relay", targets: ["PhoneIORelay"])
]

let relayTargets: [Target] = [
  .target(name: "PhoneIORelayProtocol", swiftSettings: swiftSettings),
  .target(
    name: "PhoneIORelayKit",
    dependencies: [
      "PhoneIORelayProtocol",
      .product(name: "Hummingbird", package: "hummingbird"),
      .product(name: "HummingbirdWebSocket", package: "hummingbird-websocket"),
      .product(name: "NIOCore", package: "swift-nio"),
      .product(name: "APNS", package: "APNSwift"),
      .product(name: "Crypto", package: "swift-crypto")
    ],
    swiftSettings: swiftSettings
  ),
  .executableTarget(
    name: "PhoneIORelay",
    dependencies: ["PhoneIORelayKit"],
    swiftSettings: swiftSettings
  ),
  .testTarget(
    name: "PhoneIORelayKitTests",
    dependencies: [
      "PhoneIORelayKit",
      .product(name: "HummingbirdTesting", package: "hummingbird"),
      .product(name: "NIOCore", package: "swift-nio")
    ],
    swiftSettings: swiftSettings
  )
]

let appProducts: [Product] = [
  .library(name: "PhoneIOCore", targets: ["PhoneIOCore"]),
  .library(name: "PhoneIOHelperKit", targets: ["PhoneIOHelperKit"]),
  .library(name: "PhoneIOCLI", targets: ["PhoneIOCLI"])
]

let appTargets: [Target] = [
  .target(
    name: "PhoneIOCore",
    dependencies: ["PhoneIORelayProtocol"],
    resources: [.process("Resources")],
    swiftSettings: swiftSettings
  ),
  .target(
    name: "PhoneIOHelperKit",
    dependencies: [
      "PhoneIOCore",
      .product(name: "Hummingbird", package: "hummingbird"),
      .product(name: "HummingbirdWebSocket", package: "hummingbird-websocket"),
      .product(name: "APNS", package: "APNSwift"),
      .product(name: "AsyncHTTPClient", package: "async-http-client"),
      .product(name: "NIOCore", package: "swift-nio"),
      .product(name: "NIOFoundationCompat", package: "swift-nio"),
      .product(name: "NIOHTTP1", package: "swift-nio")
    ],
    resources: [.process("Resources")],
    swiftSettings: swiftSettings
  ),
  .target(
    name: "PhoneIOCLI",
    dependencies: [
      "PhoneIOHelperKit",
      .product(name: "ArgumentParser", package: "swift-argument-parser")
    ],
    swiftSettings: swiftSettings
  ),
  .testTarget(
    name: "PhoneIOCoreTests",
    dependencies: ["PhoneIOCore"],
    swiftSettings: swiftSettings
  ),
  .testTarget(
    name: "PhoneIOHelperKitTests",
    dependencies: [
      "PhoneIOHelperKit",
      "PhoneIORelayKit",
      .product(name: "Hummingbird", package: "hummingbird"),
      .product(name: "HummingbirdWebSocket", package: "hummingbird-websocket"),
      .product(name: "NIOCore", package: "swift-nio")
    ],
    swiftSettings: swiftSettings
  )
]

// The apps' libraries use Apple's frameworks; the relay is all that builds on Linux.
#if os(Linux)
  let products = relayProducts
  let targets = relayTargets
#else
  let products = appProducts + relayProducts
  let targets = appTargets + relayTargets
#endif

let package = Package(
  name: "PhoneIOKit",
  defaultLocalization: "en",
  platforms: [.macOS(.v27), .iOS(.v27), .watchOS(.v27)],
  products: products,
  dependencies: [
    .package(url: "https://github.com/hummingbird-project/hummingbird.git", from: "2.30.0"),
    .package(
      url: "https://github.com/hummingbird-project/hummingbird-websocket.git",
      from: "2.8.2"
    ),
    .package(url: "https://github.com/swift-server-community/APNSwift.git", from: "8.0.0"),
    .package(url: "https://github.com/swift-server/async-http-client.git", from: "1.37.1"),
    .package(url: "https://github.com/apple/swift-nio.git", from: "2.90.0"),
    .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.8.2"),
    .package(url: "https://github.com/apple/swift-crypto.git", from: "5.4.0")
  ],
  targets: targets,
  swiftLanguageModes: [.v6]
)
