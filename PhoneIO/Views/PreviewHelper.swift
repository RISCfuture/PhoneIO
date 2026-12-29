import Foundation
import PhoneIOCore

/// Sample data for previews.
enum PreviewHelper {
  static let pairingLink = SampleData.invitation.url

  static let captions = SampleData.conversation.enumerated().map { index, line in
    Caption(id: index, speaker: line.speaker, text: line.text)
  }

  /// A model connected to a stand-in for the Mac.
  static func model(
    mac: LaunchOptions.Script.Mac = .connected,
    sessions: LaunchOptions.Script.Sessions = .several
  ) -> AppModel {
    model(.init(mac: mac, sessions: sessions))
  }

  /// A model whose Mac, call and permissions follow a script.
  static func model(_ script: LaunchOptions.Script) -> AppModel {
    let model = AppModel(services: .scripted(script))
    model.connect()
    return model
  }

  /// A call that has got as far as its captions, and a draft if one is given.
  static func call(draft: InstructionDraft? = nil, isDraftSent: Bool = false) -> OngoingCall {
    var call = OngoingCall(id: CallID(), phase: .connecting, subject: SampleData.waiting.key)
    call.connect()
    call.offersSpeaker = true
    if let draft { call.take(draft) }
    if isDraftSent { call.confirmSent(nil) }
    captions.forEach { call.append($0.text, from: $0.speaker) }
    return call
  }
}
