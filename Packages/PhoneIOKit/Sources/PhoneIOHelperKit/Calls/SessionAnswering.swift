import PhoneIOCore

/// The sessions a call can be about, and the way to answer one.
protocol SessionAnswering: Sendable {
  var summaries: [SessionSummary] { get async }

  /// The session's most recent exchanges, oldest first; none when it has worked anywhere but in
  /// `folder` or inside it.
  func history(of key: SessionKey, within folder: String) async -> [SessionHistory.Exchange]

  /// Whether the session was watched from its start and worked nowhere but in `folder` or inside
  /// it, so that what it knows comes from there.
  func hasWorkedOnly(within folder: String, session key: SessionKey) async -> Bool

  func reply(to request: ReplyRequest) async -> ReplyResult
}

extension SessionRegistry: SessionAnswering {}
