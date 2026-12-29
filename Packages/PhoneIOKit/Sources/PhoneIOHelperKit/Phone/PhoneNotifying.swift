public import PhoneIOCore

/// Puts a notification on the paired phone.
public protocol PhoneNotifying: Sendable {
  func notify(_ notice: PhoneNotice, phone: PhoneRegistration) async throws
}

/// A notification about one session.
public struct PhoneNotice: Sendable, Equatable {
  public let session: SessionKey
  public let title: String
  public let body: String

  /// Whether the notification offers to call about the session.
  public let offersCallBack: Bool

  public init(session: SessionKey, title: String, body: String, offersCallBack: Bool) {
    self.session = session
    self.title = title
    self.body = body
    self.offersCallBack = offersCallBack
  }
}
