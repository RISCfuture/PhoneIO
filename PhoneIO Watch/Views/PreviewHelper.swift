import Foundation
import PhoneIOCore

extension PairingInvitation {
  static let preview = Self(endpoint: nil, token: "preview", macName: "Hephaestus")
}

extension WatchCall {
  static var previewWithDraft: Self {
    var call = Self(id: CallID(), phase: .talking)
    call.take(InstructionDraft(text: "Rename the helper’s log file and run the tests again."))
    return call
  }
}
