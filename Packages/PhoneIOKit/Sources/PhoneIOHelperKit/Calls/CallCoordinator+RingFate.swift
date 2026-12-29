import PhoneIOCore

extension CallCoordinator {
  /// What has become of a ring, as far as the latest call's record tells.
  func fate(of call: CallID) -> RingFate {
    guard let latestRecord, latestRecord.id == call else { return .settled }
    return switch latestRecord.outcome {
      case nil: .pending
      case .cancelled(.unanswered), .ended(.declined), .ended(.unanswered), .ended(.filtered):
        .missed
      case .cancelled(.phoneUnreachable), .cancelled(.voiceEnded), .ended(.failed):
        .cutOff
      default: .settled
    }
  }
}
