public import Foundation

/// A multiple-choice question an agent put to the person in the middle of a turn, which stays
/// paused until it is answered.
public struct PendingAsk: Codable, Sendable, Equatable {
  /// The agent's own identifier for this asking.
  public let id: String

  public let questions: [Question]

  public let askedAt: Date

  public init(id: String, questions: [Question], askedAt: Date) {
    self.id = id
    self.questions = questions
    self.askedAt = askedAt
  }

  /// Pairs each question with its answer, as the agent expects them.
  ///
  /// - Parameter answers: One answer per question, in order: an option's label, several labels
  ///   separated by commas, or the person's own words.
  /// - Returns: `nil` unless there is an answer for every question.
  public func answersByQuestion(_ answers: [String]) -> [String: String]? {
    guard answers.count == questions.count, !answers.contains(where: \.isEmpty) else { return nil }
    return Dictionary(zip(questions.map(\.question), answers)) { first, _ in first }
  }

  /// One question and the choices offered for it.
  public struct Question: Codable, Sendable, Equatable {
    /// A label of a word or two, such as “Database”.
    public let header: String

    public let question: String

    public let options: [Option]

    /// Whether several options may be chosen.
    public let allowsSeveral: Bool

    public init(header: String, question: String, options: [Option], allowsSeveral: Bool) {
      self.header = header
      self.question = question
      self.options = options
      self.allowsSeveral = allowsSeveral
    }
  }

  /// One choice for a question.
  public struct Option: Codable, Sendable, Equatable {
    public let label: String

    /// What choosing it leads to, when the agent said.
    public let explanation: String?

    public init(label: String, explanation: String? = nil) {
      self.label = label
      self.explanation = explanation
    }
  }
}
