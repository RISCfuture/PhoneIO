public import Foundation

/// The payload of the VoIP push that makes the phone ring.
public struct CallAnnouncement: Codable, Sendable, Equatable {
  public let call: UUID

  /// Who the phone shows as calling: a generic label that names no project.
  public let caller: String

  public init(call: UUID, caller: String) {
    self.call = call
    self.caller = caller
  }
}

/// What a notification's sender and the phone app agree on.
public enum PhoneAlert {
  /// The notification category that offers to call back.
  public static let callBackCategory = "codes.tim.PhoneIO.call-back"

  /// The field of a notification's payload that names its session.
  public static let sessionField = "session"
}

/// The kind of device a push is for, each of which runs an app of its own.
public enum PushDevice: String, Codable, Sendable, CaseIterable {
  case phone
  case watch

  /// The bundle identifier of the device's app, given the phone app's.
  public func appIdentifier(besidePhoneApp phoneApp: String) -> String {
    switch self {
      case .phone: phoneApp
      case .watch: phoneApp + ".watchkitapp"
    }
  }
}

/// Which of Apple's push services issued a phone's tokens.
public enum PushEnvironment: String, Codable, Sendable, CaseIterable {
  /// The sandbox service, which serves apps installed from Xcode.
  case development

  /// The service for apps from TestFlight and the App Store.
  case production
}
