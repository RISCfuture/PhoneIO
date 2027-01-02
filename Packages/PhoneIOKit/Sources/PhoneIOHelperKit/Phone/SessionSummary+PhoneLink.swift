import PhoneIOCore

extension [SessionSummary] {
  /// The UTF-8 bytes of answers one list may carry. JSON escapes a character into at most six, so
  /// a list within this allowance fits in one relay message.
  private static var answerAllowance: Int { 40 << 10 }

  /// The summaries with each long answer cut down to its closing text, so that the list fits in
  /// one message through a relay.
  var fittingThePhoneLink: [SessionSummary] {
    let share = Self.answerAllowance / Swift.max(count, 1)
    return map { $0.withAnswer(fitting: share) }
  }
}

extension SessionSummary {
  fileprivate func withAnswer(fitting bytes: Int) -> Self {
    guard let finishedTurn, finishedTurn.answer.utf8.count > bytes else { return self }
    return Self(
      key: key,
      workingDirectory: workingDirectory,
      status: status,
      finishedTurn: FinishedTurn(
        id: finishedTurn.id,
        answer: finishedTurn.answer.closing(fitting: bytes),
        endedAt: finishedTurn.endedAt
      ),
      ask: ask
    )
  }
}

extension String {
  /// The end of a text longer than `bytes` of UTF-8, after an ellipsis.
  fileprivate func closing(fitting bytes: Int) -> String {
    "…" + self[utf8.index(utf8.endIndex, offsetBy: -bytes)...]
  }
}
