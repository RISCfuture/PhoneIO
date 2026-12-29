/**
 A named place in the app’s help book.

 Every help button names one of these rather than a bare string. Each is an `<a name="…">` in the
 HTML under `Help/PhoneIO Helper.help`, and a misspelled one silently opens the book’s first page,
 so `Scripts/build-help-book.sh` fails the build when this enum names one the book doesn’t define.

 The raw values name the topic, which is also the page’s file name. They are never translated.
 */
enum HelpAnchor: String {
  /// The steps of the Set Up PhoneIO window.
  case setUp = "set-up"

  /// The OpenAI API key.
  case openAIKey = "openai-key"

  /// The Apple push key.
  case pushKey = "push-key"

  /// Pairing and unpairing the iPhone.
  case pairing = "pairing"

  /// Launch at login, the command-line tool and crash reports.
  case generalSettings = "general-settings"

  /// The folders calls may draw on, and what is sent to OpenAI.
  case projects = "projects"

  /// When the phone rings, and the Ringing settings.
  case ringing = "ringing"

  /// What happens on a call, and the Calls settings.
  case calls = "on-a-call"

  /// Checking for new versions.
  case updates = "updates"
}
