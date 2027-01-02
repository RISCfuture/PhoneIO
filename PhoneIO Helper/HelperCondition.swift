import Foundation
import PhoneIOHelperKit

extension HelperCondition {
  var symbol: BrandSymbol {
    switch self {
      case .ringing: .ringing
      case .onCall: .onCall
      case .needsAttention: .attention
      case .waiting, .idle: .signal
    }
  }

  /// Whether to dim the symbol's signal part, which tells an idle helper from one with sessions
  /// waiting.
  var dimsSignal: Bool { self == .idle }

  /// The state in words, for VoiceOver.
  var summary: LocalizedStringResource {
    switch self {
      case .ringing: "PhoneIO: calling your iPhone"
      case .onCall: "PhoneIO: on a call"
      case .needsAttention(let trouble): "PhoneIO: \(trouble.statement)"
      case .waiting(let sessions): "PhoneIO: \(sessions) sessions ready for you"
      case .idle: "PhoneIO: no sessions ready for you"
    }
  }
}
