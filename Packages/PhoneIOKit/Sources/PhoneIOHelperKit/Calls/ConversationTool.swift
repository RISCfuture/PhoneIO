import Foundation

/// A tool the model behind the voice may call during a call about a session.
enum ConversationTool: String, CaseIterable {
  case searchCode = "search_code"
  case readFile = "read_file"
  case listFiles = "list_files"
  case gitStatus = "git_status"
  case readSession = "read_session"
  case askSession = "ask_session"
  case proposeInstruction = "propose_instruction"
  case proposeAnswers = "propose_answers"
  case sendInstruction = "send_instruction"
  case nextSession = "next_session"
  case endCall = "end_call"

  /// The tools that look things up in the project.
  static let lookups: [Self] = [
    .searchCode, .readFile, .listFiles, .gitStatus, .readSession, .askSession
  ]

  /// The tools that draft and send what the person decides, move on to the next session, and end
  /// the call.
  static let drafting: [Self] = [
    .proposeInstruction, .proposeAnswers, .sendInstruction, .nextSession, .endCall
  ]

  private static let laterAnswer =
    "The answer to this later question, in the same form; null when the agent asked fewer."

  var definition: VoiceTool {
    VoiceTool(name: rawValue, description: summary, parameters: parameters)
  }

  private var summary: String {
    switch self {
      case .searchCode:
        "Search the project’s files with a regular expression. Returns matching lines as path:line: text."
      case .readFile:
        "Read part of a file in the project, with line numbers."
      case .listFiles:
        "List the entries of a folder in the project."
      case .gitStatus:
        "Show the project’s git branch, changed files and five most recent commits."
      case .readSession:
        """
        Read the session’s recent exchanges, oldest first: what the developer asked the coding \
        agent and what it answered. Use it for questions about what the agent did or said earlier.
        """
      case .askSession:
        """
        Put a question to the coding agent itself, through a copy of the session that knows \
        everything said in it but cannot read files or run anything. It takes up to a minute, so \
        use it only when the other tools cannot answer, and tell the developer you are checking \
        with the agent.
        """
      case .proposeInstruction:
        """
        Draft the instruction for the coding agent. The phone shows it and the voice reads it to \
        the developer word for word. Call it again to reword the draft.
        """
      case .proposeAnswers:
        """
        Draft the developer’s answers to the multiple-choice question a session is paused on, in \
        place of an instruction. The phone shows them and the voice reads them out. Call it again \
        to change them.
        """
      case .sendInstruction:
        """
        Send the drafted instruction or answers to the coding agent. Call it only after the \
        developer has heard the current draft and agreed. It reports whether it was delivered.
        """
      case .nextSession:
        """
        Leave the current session as it is and turn the call to the next waiting session. Call it \
        only when the developer says to leave this one.
        """
      case .endCall:
        """
        End the call. Call it only when the developer says goodbye or asks to hang up; anything \
        drafted and not yet sent is dropped.
        """
    }
  }

  private var parameters: [VoiceTool.Parameter] {
    switch self {
      case .searchCode:
        [
          .init("pattern", "The regular expression to search for."),
          .init("glob", "Limits the search to matching paths, such as *.swift.", isRequired: false)
        ]
      case .readFile:
        [
          .init("path", "The file’s path, relative to the project folder."),
          .init(
            "start_line",
            "The first line to read; 1 when null.",
            kind: .integer,
            isRequired: false
          ),
          .init(
            "line_count",
            "How many lines to read; 200 when null.",
            kind: .integer,
            isRequired: false
          )
        ]
      case .listFiles:
        [
          .init(
            "path",
            "The folder’s path relative to the project; null for its top.",
            isRequired: false
          )
        ]
      case .gitStatus, .sendInstruction, .nextSession, .endCall:
        []
      case .proposeAnswers:
        [
          .init(
            "first",
            """
            The answer to the first question: the chosen option’s label exactly as written, \
            several labels separated by commas where the question allows several, or the \
            developer’s own words when no option fits.
            """
          ),
          .init("second", Self.laterAnswer, isRequired: false),
          .init("third", Self.laterAnswer, isRequired: false),
          .init("fourth", Self.laterAnswer, isRequired: false)
        ]
      case .askSession:
        [.init("question", "The question, complete enough to stand on its own.")]
      case .readSession:
        [
          .init(
            "turns",
            "How many of the latest exchanges to read; 3 when null.",
            kind: .integer,
            isRequired: false
          )
        ]
      case .proposeInstruction:
        [
          .init(
            "text",
            """
            The instruction, written as the developer’s own message to the coding agent: direct, \
            self-contained, and limited to what they asked for.
            """
          )
        ]
    }
  }

  /// The arguments of a call to any of the tools.
  struct Arguments: Decodable {
    var pattern: String?
    var glob: String?
    var path: String?
    var startLine: Int?
    var lineCount: Int?
    var turns: Int?
    var question: String?
    var text: String?
    var first: String?
    var second: String?
    var third: String?
    var fourth: String?

    /// The answers to a multiple-choice asking, in the order of its questions.
    var answers: [String] {
      [first, second, third, fourth]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
    }

    init(json: String) {
      self = (try? JSONDecoder().decode(Self.self, from: Data(json.utf8))) ?? .init()
    }

    private init() {}

    enum CodingKeys: String, CodingKey {
      case pattern
      case glob
      case path
      case startLine = "start_line"
      case lineCount = "line_count"
      case turns
      case question
      case text
      case first
      case second
      case third
      case fourth
    }
  }
}
