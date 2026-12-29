import Foundation

/// Identifying details read from the running app's bundle.
struct AppInfo: Equatable {
  static var current: Self {
    let info = Bundle.main.infoDictionary ?? [:]
    func string(_ key: String) -> String? {
      (info[key] as? String).flatMap { $0.isEmpty ? nil : $0 }
    }
    return Self(
      name: string("CFBundleName") ?? "PhoneIO Helper",
      version: string("CFBundleShortVersionString") ?? "—",
      build: string("CFBundleVersion") ?? "—",
      copyright: string("NSHumanReadableCopyright") ?? ""
    )
  }

  let name: String
  let version: String
  let build: String
  let copyright: String
}

/// A Swift package that ships in the app, as the About window credits it.
struct Acknowledgement: Identifiable, Equatable {
  let name: String
  let license: String
  let url: URL

  var id: String { name }
}

extension Acknowledgement {
  private static let apache = "Apache 2.0"
  private static let MIT = "MIT"

  /// The packages of `CREDITS.md` that ship in the helper.
  static let packages = [
    package("APNSwift", apache, "swift-server-community/APNSwift"),
    package("async-http-client", apache, "swift-server/async-http-client"),
    package("compress-nio", apache, "adam-fowler/compress-nio"),
    package("GitHubUpdateChecker", MIT, "RISCfuture/GitHubUpdateChecker"),
    package("Hummingbird", apache, "hummingbird-project/hummingbird"),
    package("HummingbirdWebSocket", apache, "hummingbird-project/hummingbird-websocket"),
    package("NetworkImage", MIT, "gonzalezreal/NetworkImage"),
    package("sentry-cocoa", MIT, "getsentry/sentry-cocoa"),
    package("swift-algorithms", apache, "apple/swift-algorithms"),
    package("swift-argument-parser", apache, "apple/swift-argument-parser"),
    package("swift-asn1", apache, "apple/swift-asn1"),
    package("swift-async-algorithms", apache, "apple/swift-async-algorithms"),
    package("swift-atomics", apache, "apple/swift-atomics"),
    package("swift-certificates", apache, "apple/swift-certificates"),
    package("swift-cmark", "BSD 2-Clause", "swiftlang/swift-cmark"),
    package("swift-collections", apache, "apple/swift-collections"),
    package("swift-configuration", apache, "apple/swift-configuration"),
    package("swift-crypto", apache, "apple/swift-crypto"),
    package("swift-distributed-tracing", apache, "apple/swift-distributed-tracing"),
    package("swift-http-structured-headers", apache, "apple/swift-http-structured-headers"),
    package("swift-http-types", apache, "apple/swift-http-types"),
    package("swift-log", apache, "apple/swift-log"),
    package("swift-markdown-ui", MIT, "gonzalezreal/swift-markdown-ui"),
    package("swift-metrics", apache, "apple/swift-metrics"),
    package("swift-nio", apache, "apple/swift-nio"),
    package("swift-nio-extras", apache, "apple/swift-nio-extras"),
    package("swift-nio-http2", apache, "apple/swift-nio-http2"),
    package("swift-nio-ssl", apache, "apple/swift-nio-ssl"),
    package("swift-nio-transport-services", apache, "apple/swift-nio-transport-services"),
    package("swift-numerics", apache, "apple/swift-numerics"),
    package("swift-service-context", apache, "apple/swift-service-context"),
    package("swift-service-lifecycle", apache, "swift-server/swift-service-lifecycle"),
    package("swift-system", apache, "apple/swift-system"),
    package("swift-websocket", apache, "hummingbird-project/swift-websocket")
  ]

  private static func package(_ name: String, _ license: String, _ repository: String) -> Self {
    Self(name: name, license: license, url: URL(string: "https://github.com/\(repository)")!)
  }
}
