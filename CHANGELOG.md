# Changelog

Release notes for PhoneIO. The version headings are what
`Scripts/release-notes.sh` reads, and what the Release workflow attaches to a
GitHub release — so a heading is `## <version>`, matching the tag exactly.

## 1.0

The first release. PhoneIO calls your iPhone when a Claude Code or Codex session
on your Mac needs your answer and you’re away from the screen.

### Requirements

- A Mac with macOS 27.3 and an iPhone with iOS 27.3.
- PhoneIO Helper, the free menu bar app for the Mac.
- Claude Code, Codex or both.
- Your own OpenAI API key, with a spending limit set on it. Calls are billed
  to it.

### New

- Your iPhone rings when a session asks a question or is blocked and you’ve been
  away from your Mac.
- Your iPhone reaches your Mac with no network setup, through PhoneIO’s relay,
  encrypted end to end. When both use Tailscale, they connect directly.
- You need no Apple push key or Apple Developer account: the helper rings through
  PhoneIO’s open-source push relay. You can use a push key of your own, or a relay
  you host, in its place.
- A voice agent tells you what the session did and what it needs, and answers
  your questions about the project.
- It drafts your reply, shows it on the phone and reads it back. Nothing is sent
  until you confirm it.
- Instructions whose wording points to production or to something hard to undo,
  like a deploy, a push to the main branch or a force push, need a tap and Face ID
  or your passcode.
- You choose which project folders calls may draw on.
- A missed or declined call leaves a notification with a Call Back button.
- The phone never rings on its own while a microphone is in use, or from 10 at
  night to 8 in the morning unless you change those hours.
- A daily spending limit, $5 unless you change it, stops further calls once the
  estimated cost reaches it.
