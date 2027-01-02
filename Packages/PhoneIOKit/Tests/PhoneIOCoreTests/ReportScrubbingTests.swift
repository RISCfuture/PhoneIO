import PhoneIOCore
import Testing

@Suite
struct `Crash report scrubbing` {
  @Test(arguments: [
    ("open failed: /Users/name/My Projects/Secret", "open failed: ⟨redacted⟩"),
    ("open failed:/Users/name/Projects/Secret", "open failed:⟨redacted⟩"),
    ("~/Projects/Secret is missing", "⟨redacted⟩"),
    ("//Users/name/Secret", "⟨redacted⟩"),
    ("file:/Users/name/Secret", "file:⟨redacted⟩"),
    ("Projects/Secret/App.swift", "⟨redacted⟩"),
    ("cannot read Secret/App.swift today", "cannot read ⟨redacted⟩"),
    ("in Projects/Secret/ now", "in ⟨redacted⟩"),
    ("open:Projects/.env\nnext line", "open:⟨redacted⟩\nnext line"),
    ("~name/Secret", "⟨redacted⟩"),
    ("GET https://example.com/a/b failed", "GET ⟨redacted⟩ failed"),
    ("wss://10.0.0.2:8080/link closed", "⟨redacted⟩ closed"),
    ("mail name@example.com now", "mail ⟨redacted⟩ now")
  ])
  func `redacts addresses and paths`(_ text: String, _ redacted: String) {
    #expect(ReportScrubbing.redacted(text) == redacted)
  }

  @Test(arguments: [
    "and/or, N/A, 1/2 and 2026/01/02",
    "TCP/IP input/output over HTTP/1.1 as application/json",
    "Unexpectedly found nil in PhoneIOCore.Sessions.title(for:)",
    "PhoneIOCore/Sessions.swift:12: Fatal error: Index out of range",
    "Fatal error: no value: file PhoneIOCore/Sessions.swift, line 12"
  ])
  func `leaves prose, symbol names and failure locations alone`(_ text: String) {
    #expect(ReportScrubbing.redacted(text) == text)
  }

  @Test
  func `redacts a path that follows a failure location`() {
    let text = "PhoneIOCore/Sessions.swift:12: Fatal error: no Projects/Secret/App.swift"

    #expect(
      ReportScrubbing.redacted(text)
        == "PhoneIOCore/Sessions.swift:12: Fatal error: no ⟨redacted⟩"
    )
  }

  @Test
  func `keeps only the context that describes the build and the class of device`() {
    let context: [String: [String: Any]] = [
      "app": ["app_version": "1.0", "device_app_hash": "0a1b"],
      "culture": ["locale": "en_US", "timezone": "America/Denver"],
      "device": ["model": "Mac16,1", "locale": "en_US"],
      "user info": ["path": "/Users/name"]
    ]

    let kept = ReportScrubbing.diagnosticContext(context)

    #expect(kept.mapValues { $0.keys.sorted() } == ["app": ["app_version"], "device": ["model"]])
  }
}
