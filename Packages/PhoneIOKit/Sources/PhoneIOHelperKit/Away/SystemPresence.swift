import CoreAudio
import CoreGraphics
import Foundation

/// Reads the person's presence from the window server and the audio system.
struct SystemPresence: PresenceSensing {
  private static let screenLockedKey = "CGSSessionScreenIsLocked"

  /// Matches input events of every kind.
  private static let anyInput = CGEventType(rawValue: ~0)

  private static var isScreenLocked: Bool {
    let session = CGSessionCopyCurrentDictionary() as? [String: Any]
    return session?[screenLockedKey] as? Bool ?? false
  }

  private static var idle: Duration {
    guard let anyInput else { return .zero }
    return .seconds(
      CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    )
  }

  private static var isMicrophoneInUse: Bool {
    guard
      let device = value(
        of: kAudioHardwarePropertyDefaultInputDevice,
        on: AudioObjectID(kAudioObjectSystemObject)
      )
    else { return false }
    return value(of: kAudioDevicePropertyDeviceIsRunningSomewhere, on: device) ?? 0 != 0
  }

  /// Reads a 32-bit property of an audio object; `nil` when the object has no such property.
  private static func value(of selector: AudioObjectPropertySelector, on object: AudioObjectID)
    -> UInt32?
  {
    var address = AudioObjectPropertyAddress(
      mSelector: selector,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    let status = unsafe AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value)
    return status == noErr ? value : nil
  }

  func presence() -> Presence {
    Presence(
      isScreenLocked: Self.isScreenLocked,
      isDisplayAsleep: CGDisplayIsAsleep(CGMainDisplayID()) != 0,
      idle: Self.idle,
      isMicrophoneInUse: Self.isMicrophoneInUse
    )
  }
}
