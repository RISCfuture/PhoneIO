# PhoneIO

[![CI](https://github.com/RISCfuture/PhoneIO/actions/workflows/ci.yml/badge.svg)](https://github.com/RISCfuture/PhoneIO/actions/workflows/ci.yml)
[![Linters](https://github.com/RISCfuture/PhoneIO/actions/workflows/lint.yml/badge.svg)](https://github.com/RISCfuture/PhoneIO/actions/workflows/lint.yml)
[![Periphery](https://github.com/RISCfuture/PhoneIO/actions/workflows/periphery.yml/badge.svg)](https://github.com/RISCfuture/PhoneIO/actions/workflows/periphery.yml)
[![Platform](https://img.shields.io/badge/platform-iOS%2027%20%7C%20macOS%2027-lightgrey.svg)](https://developer.apple.com/)

PhoneIO phones you on your iPhone when a Claude Code or Codex session on your Mac is ready
for you and you're away from the screen. A voice agent tells you what the session
did and what it needs, answers your questions about the project, drafts your reply and
reads it back, and then starts the session's next turn with it.

PhoneIO has not been released. Until it is, you build it from source. The
[website](https://riscfuture.github.io/PhoneIO/) has the
[privacy policy](https://riscfuture.github.io/PhoneIO/privacy.html) and
[support](https://riscfuture.github.io/PhoneIO/support.html) pages.

## Parts

- **PhoneIO** (iPhone): rings through PushKit and CallKit, and carries the audio over
  WebRTC.
- **PhoneIO for Apple Watch** (optional, installed with the iPhone app): places and takes
  calls on your wrist. The watch rings along with the iPhone while the iPhone is locked
  or out of touch with the Mac, and answering or declining on one stops the other.
  watchOS has no WebRTC, so the watch sends its audio to the Mac over the relay link as
  Opus, and the Mac passes it to OpenAI.
- **PhoneIO Helper** (Mac menu bar): watches the sessions, decides when to call, sends
  the push and runs the voice agent's tools.
- **`phoneio`** (command line): installed inside PhoneIO Helper.
- **The Claude Code mod** ([`mods/claude`](mods/claude)) and the
  [Codex hook](mods/codex/README.md): report each session to the helper.

## How a call happens

1. The mod (Claude Code) or a command hook (Codex) reports each finished turn to the
   helper over a Unix socket.
2. The helper decides whether the turn asks a question or is blocked. For a shared
   project, when you seem to be away and the phone could be rung, a small OpenAI model
   reads the last 2,000 characters of the agent's answer, with what look like secrets
   blanked out; otherwise, or when the model can't be reached, the helper judges by the
   closing words alone, on the Mac. A turn that only reports finished
   work doesn't ring; with **Notify my iPhone when a session finishes and asks
   nothing** on under **Settings ▸ Ringing**, the phone gets a notification instead
   once you are away.
3. If you are away, the Mac warns you for 20 seconds, then rings your phone with a
   VoIP push, which it hands to PhoneIO’s [push relay](#privacy) to pass on to Apple
   (or sends straight to Apple, with a push key of your own).
4. The phone rings. When you answer, it connects to OpenAI's live speech-to-speech API.
   The Mac creates the session, so the API key never reaches the phone.
5. The agent briefs you and answers follow-up questions with read-only tools on the
   Mac: search code, read and list files, git status, read the session's recent
   exchanges, and ask a copy of the session, which answers from its conversation
   alone and has no tools. The copy is asked only when the helper watched the session
   start fresh, not resumed, and saw it work nowhere but in the shared folder.
6. It drafts an instruction, shows it on the phone and reads it back. You confirm it
   aloud once it has been read out, or with a tap.
7. The helper starts the new turn: as your own prompt in Claude Code, or with
   `codex queue` in Codex. A session that is still at work keeps the instruction in
   its own queue and starts on it when that work ends. Until the session takes it,
   the helper keeps it in `~/.phoneio/outbox.json`, so a helper that quits mid-way
   hands it over when the session next reports, for up to two hours.
   A draft is kept from the moment it is read back, in `~/.phoneio/drafts.json` and on
   the phone, so a call that is cut off or an app that quits loses nothing: a tap
   already made is repeated when the phone reaches the Mac again, and a draft not yet
   sent is offered in the app under **Unsent Instructions**.
8. The line stays open for about 45 seconds in case the agent comes straight back with
   another question, so the phone doesn't ring again a moment after you hang up.

A Claude Code session that pauses on a multiple-choice question rings as well. The
agent puts the choices to you, and your answer closes the question at the Mac and lets
the turn go on. When several sessions wait, one call goes through them in turn, the
one that has waited longest first; say so if you'd rather leave one as it is.

## Requirements

- A Mac with macOS 27.3 and an iPhone with iOS 27.3. An Apple Watch with watchOS 27.3
  is optional.
- Xcode 27.3 and Swift 6.4 to build.
- Claude Code, Codex or both. The Codex CLI must have the `codex queue` command.
- An OpenAI API key **with a spending limit set on it** in your OpenAI account. Calls
  are billed to it.

The iPhone reaches the Mac with no network setup, through PhoneIO’s relay, encrypted end
to end. [Tailscale](https://tailscale.com) is optional: when it is installed and
connected on the Mac, the helper publishes its phone link to your tailnet, on HTTPS port
8443 of the Mac’s Tailscale name (unless that port already serves something else), and an
iPhone on the same tailnet, with HTTPS certificates enabled, connects directly. The phone
tries that way first and turns to the relay after about a second.

No Apple push key is needed to ring a phone app signed by PhoneIO’s developer: the
helper rings through PhoneIO’s relay, which holds that key.

To build under your own team, change the development team and bundle identifiers in
the project. PhoneIO’s relay can’t ring that build, so you also need an App ID with
push notifications enabled and an APNs key (`.p8`) from your Apple Developer account:
[use the key directly](#using-your-own-push-key), passing your identifier to
`phoneio keys push --app-id`, or [run your own relay](#running-your-own-relay) with it.

## Install and set up

1. In `PhoneIO.xcodeproj`, run the **PhoneIO Helper** scheme on your Mac and the
   **PhoneIO** scheme on your iPhone. The helper must be running for calls, and for
   every command below except `install` and `uninstall`.

   The helper opens **Set Up PhoneIO** the first time it runs, and that window does
   everything below: each step shows whether it is done and has one button that does
   it. You can reopen it from the menu bar item. The same steps from Terminal follow.

2. `phoneio` is inside the helper's bundle. **Settings ▸ General ▸ Install…** links it
   into a folder on your `PATH`; or point a shell alias at it, adjusting the path to
   wherever you keep the app:

   ```sh
   alias phoneio='"/Applications/PhoneIO Helper.app/Contents/Resources/phoneio"'
   ```

3. Register the Claude Code mod and the Codex hook. This shows a diff of
   `~/.claude/settings.json` and `~/.codex/hooks.json` and writes only if you approve.

   ```sh
   phoneio install
   ```

   Then start a new Claude Code session, and in Codex run `/hooks` to trust the hook.

4. Give the helper your OpenAI key. It keeps it in the Mac's Keychain.

   ```sh
   pbpaste | phoneio keys openai      # or: phoneio keys openai --env-file <file>
   ```

5. Pair the phone: run `phoneio pair`, tap **Scan Pairing Code** in the iPhone app
   (or scan the code with the Camera app), and agree when the app asks whether to pair
   with that Mac.
   (`phoneio pair --local` pairs an iOS Simulator on the same Mac.)
   To ring through the relay, the phone registers with it, so keep PhoneIO open on
   the iPhone while it can reach the Mac.
6. Share the projects that calls may draw on:

   ```sh
   phoneio projects add ~/path/to/project
   ```

7. Check the setup, then place a test call:

   ```sh
   phoneio doctor
   phoneio call
   ```

### Using your own push key

In place of the relay, the helper can send pushes straight to Apple with a key from
your own Apple Developer account, for a phone app signed by your team. Choose
**Settings ▸ Calls ▸ Use My Own Push Key…** in the helper, or run:

```sh
phoneio keys push --key-file AuthKey_<key id>.p8 --key-id <key id> --team-id <team id>
```

Add `--production` if the phone app is signed for distribution. The key is kept in the
Mac's Keychain, and rings and notifications don’t go through a relay. The relay still
carries the link between the phone and the Mac when the phone can’t reach the Mac
directly. To go back, choose **Use PhoneIO’s Relay** or run `phoneio relay`.

## Using it

| Command | Does |
| --- | --- |
| `phoneio sessions` | Lists the sessions the helper is watching |
| `phoneio reply [--session <key>] "…"` | Starts a new turn without a call |
| `phoneio call [--session <key>]` | Rings the phone now and prints what is said |
| `phoneio transcript` | Prints what was said in the latest call |
| `phoneio rehearse [--session <key>] "…" "…"` | Tries a call without the phone: speaks your lines to the voice agent and prints what is said |
| `phoneio spending` | Shows what today's calls used and roughly cost |
| `phoneio leaving`, `phoneio back` | Says you're leaving the Mac, or are back |
| `phoneio away` | Shows whether you count as away, and why the phone would or wouldn't ring |
| `phoneio projects [list\|add\|remove]` | Chooses the folders calls may draw on |
| `phoneio unpair` | Disconnects the paired phone |
| `phoneio keys push …` | Rings with your own push key in place of the relay |
| `phoneio relay [--url https://…]` | Rings through PhoneIO’s relay, or one you host |
| `phoneio uninstall` | Removes the mod, the Codex hooks and unsent drafts and instructions; keeps settings and keys |

In Claude Code, `/call-me` does what `phoneio leaving` does, and `/call-me off` what
`phoneio back` does.

## When it rings

A session rings only if it is waiting in a shared project and its last answer asks a
question or says it is blocked. By default:

| Situation | Rings when |
| --- | --- |
| Screen locked or display asleep | The turn ended 90 seconds ago and there has been no input for 60 seconds |
| Screen unlocked | There has been no input for 5 minutes |
| After `phoneio leaving` or `/call-me` | The screen locks, the display sleeps, or there is no input for 20 seconds |

- The phone never rings on its own while a microphone is in use, or from 22:00 to
  08:00. A call you ask for (**Call Me Now**, `phoneio call`) rings anyway.
- Except after `leaving`, the Mac warns for 20 seconds first; using the Mac calls the
  ring off.
- A turn rings once. An unanswered call stops after 45 seconds, and a ringing phone
  stops if you return to the Mac.
- When the phone doesn't ring for one of these reasons, or you miss or decline the
  call, it gets a notification with a **Call back** button.
- While a turn waits for you the helper keeps the Mac from sleeping, for up to an hour
  on battery.

**Do Not Disturb** in the helper's panel stops both calls and notifications until you
turn it off, across restarts; a session that is still waiting then rings as usual.
Quitting the helper does the same, and the agents carry on without it. A Focus on the
phone that silences calls leaves one quiet notification per turn.

**Settings ▸ Ringing** in the helper changes these times, the quiet hours and the
warning. They are kept in `~/.phoneio/settings.json`, under `away`; restart the helper
if you edit the file by hand.

## Spending

Calls are billed to your OpenAI key: the voice by the minute while a call is connected,
and the model behind it by the token. A ring that nobody answers costs nothing. The
helper adds up what each call used, prices it with the rates in `~/.phoneio/settings.json`
under `spending`, and stops placing calls for the day once that reaches `dailyLimitUSD`
(5 dollars unless you change it). The figure is the helper's estimate; your OpenAI
account's own limit is the backstop. A copy of a session, when the voice agent
consults one, uses your Claude or Codex plan instead.

## Safety

- Projects are opt-in by folder. For a session outside them, a call placed with
  `phoneio call` sends OpenAI nothing the session wrote and nothing from the folder. It
  does send what you say, the Mac's name, how many other sessions wait, the instruction
  drafted, whether that looks risky and was delivered, and, for a multiple-choice
  question, how many questions there are.
- A disk, your home folder and any folder that contains it can't be shared, and the
  helper asks before sharing a broad one such as Documents, Desktop or a hidden folder
  in your home folder.
- A session that has worked anywhere outside the folder it is in now is left out of
  calls: nothing it wrote, asked or did earlier is passed on.
- The voice agent's tools only read, and stay inside the project folder. They refuse
  files whose names say they usually hold secrets (such as environment files, saved
  logins, private keys and Terraform state) and blank out text that looks like a key,
  token or password. That filter goes by names and patterns: it is a safeguard, not a
  guarantee.
- Call audio, the Mac's name and the instructions drafted go to OpenAI. For a shared
  project, so do the agent's last message, whatever the voice agent looks up to answer
  you and, with no call in progress, the end of a turn the helper has a model judge.
- A copy of a session runs through your own Claude Code or Codex, so what the voice agent
  asks it goes to Anthropic or OpenAI under your plan.
- Code, not the model, decides whether an instruction is sent. A spoken yes counts only
  after the voice has read the draft out, and only while the phone is unlocked, unless
  `allowsSpokenYesWhileLocked` is set in `~/.phoneio/settings.json`. A yes said while
  the phone is locked sends the instruction once the phone is unlocked.
- An instruction whose words point to something that affects production (a deploy, a
  release, a push to or merge into a shared branch, taking a service offline, turning off
  authentication or tests) or is hard to undo (a force push, discarding work, deleting a
  database, exposing or rotating a credential, moving money, messaging groups of people,
  closing things in bulk) needs a tap on **Send with Face ID** (or your passcode). So does
  one that may be risky: a command, or text that isn't plain English. The voice and the
  phone say which of the three it is.
- That judgment goes by rules about words, not by what the agent will go on to do, so it
  can miss. Check the draft before you confirm it.
- The agent's question counts too: a "yes" to "Force-push main?" needs the same tap as
  asking for the force push yourself.
- Voice cannot approve permission prompts or change permission modes.
- The phone and Mac talk with a pairing token, directly over your tailnet or through the
  relay, encrypted end to end. The helper itself listens only on the loopback address and
  on a Unix socket in `~/.phoneio`, a folder only your account can open.
- Instruction text is kept only until it is delivered, or for two hours if it never is
  (or until PhoneIO next runs after that).
- Before the helper installs an update, it checks that the download is intact, signed with
  Developer ID by the same team for the same app, and not an older build. It doesn't ask
  Apple about notarization or revocation.

## Running your own relay

The relay is the `phoneio-relay` target in `Packages/PhoneIOKit`, with its `Dockerfile`
and `fly.toml` beside `Package.swift`. It only rings a phone app signed by the team
whose push key it holds. It reads these environment variables:

| Variable | Holds |
| --- | --- |
| `APNS_KEY` | The text of the APNs key file (`.p8`) |
| `APNS_KEY_ID` | The key’s identifier |
| `APNS_TEAM_ID` | Your team’s identifier |
| `GRANT_KEY` | 32 random bytes in Base64, which encrypt the grants |
| `GRANT_KEYS_RETIRED` | Optional: earlier grant keys, separated by commas, still honored |
| `APP_IDENTIFIER` | The phone app’s bundle identifier; `codes.tim.PhoneIO` if unset |
| `PORT` | The port to listen on; `8080` if unset |
| `CLIENT_ADDRESS_HEADER` | Optional: the header in which your proxy names each client’s address, such as `Fly-Client-IP`; the connecting address is used if unset |

The relay speaks plain HTTP, so put a proxy that terminates TLS in front of it.

Set `CLIENT_ADDRESS_HEADER` only if every request comes through a proxy that sets that
header itself or adds the client’s address last. Otherwise clients can forge it and dodge
the limits. Behind a proxy without it, all clients count as one network and share its
limits, including the 32 open connections. On Fly.io use `Fly-Client-IP`, which
`fly.toml` already sets, and not `X-Forwarded-For`.

The relay takes messages of up to 256 KiB, and keeps up to 1,000 links open at once, with
up to 32 connections from one network.

It keeps no list of grants, so it can’t cancel one. To void every grant at once, replace
`GRANT_KEY` and leave the old key out of `GRANT_KEYS_RETIRED`.

To host it on [Fly.io](https://fly.io), change the app name in `fly.toml` to your own,
set the variables that hold keys as Fly secrets, and deploy from `Packages/PhoneIOKit`:

```sh
fly deploy --ha=false
```

Run one machine only: the relay counts each phone’s rings, and joins each phone to its
Mac, in memory. Then point the helper at it:

```sh
phoneio relay --url https://<your app>.fly.dev
```

The link between the phone and the Mac uses the same relay address.

## Privacy

There is no PhoneIO account. Calls go to OpenAI under your own key, and a copy of a session
runs through your own Claude Code or Codex. A small relay, open
source in this repository and hosted on [Fly.io](https://fly.io), passes rings and
notifications on to Apple’s push service, and carries what the phone and the Mac say to
each other when the phone can’t reach the Mac directly through Tailscale. That
conversation is encrypted end to end, with keys made from the pairing code and a fresh
key agreement for every connection, which the relay never holds.

- **It receives** the iPhone’s two push tokens, the watch’s one if you use the watch app,
  and whether they are for Apple’s development or production push service; and, for each ring or notification, a random
  call identifier and the caller name “PhoneIO”, or the notification’s text (which
  names the shared folder), the session’s identifier and whether it offers to call back.
  It can read these while it passes them on, and so can Fly.io’s systems, where TLS ends.
- **For the link** between the phone and the Mac, it sees their network addresses, which
  end is which, a random-looking identifier for the pair (derived from the pairing code,
  which it does not reveal), and the size and timing of messages. It holds these in memory
  while the link is open, along with messages it has yet to deliver.
- **It keeps** nothing on disk and has no database. It encrypts the tokens into a grant
  that the phone gives to the Mac, which presents it with each ring. A grant lasts 30
  days from when it was issued, and using it doesn’t extend it; only the phone can get a
  new one, when it is in touch with the Mac. After you unpair and pair again, a Mac paired
  before may still be able to ring the phone until its grant runs out. Counts for rate
  limiting are held in memory. The relay’s own code doesn’t log tokens, notification text,
  addresses or the pair’s identifier.
- **It cannot read** sessions, instructions, drafts or call setup.
- **It never receives** your OpenAI key, or call audio it can read. A call on the iPhone
  sends its audio straight to OpenAI. A call on Apple Watch sends its audio to the Mac
  through the relay, encrypted end to end like the rest of the link.

With your own push key, the Mac sends pushes straight to Apple. The link still goes
through the relay when the phone can’t reach the Mac directly. The
[privacy policy](https://riscfuture.github.io/PhoneIO/privacy.html) says what each
service receives. Both apps declare what they send about themselves in a
`PrivacyInfo.xcprivacy`.

### Crash reporting

Both apps can send crash reports to [Sentry](https://sentry.io), and neither does until
you agree: each asks once, and **Send Crash Reports** in its settings changes the
answer. A report holds the error and the code that was running, the app's version, the
device's model and memory, the system version, and a random identifier for the
installation. It doesn't hold the device's name, language, region or time zone. Tracing,
launch counting and network recording are off, and breadcrumbs are reduced to their kind
and time. Web addresses, email addresses and recognizable paths are blanked out of messages
before they leave, as a best effort: a bare file or project name or a short relative path
can remain (`Shared/CrashReporting.swift`, `Shared/ReportRedaction.swift`,
`Packages/PhoneIOKit/Sources/PhoneIOCore/Diagnostics/ReportScrubbing.swift`). Debug builds
never report.

## Building and testing

```sh
swift test --package-path Packages/PhoneIOKit

xcodebuild build -project PhoneIO.xcodeproj -scheme PhoneIO \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO
xcodebuild build -project PhoneIO.xcodeproj -scheme "PhoneIO Helper" \
  -destination 'platform=macOS,arch=arm64' CODE_SIGNING_ALLOWED=NO

claude plugin validate mods/claude
claude plugin test mods/claude
npx tsc -p mods/claude --noEmit

swiftlint lint --strict
swift format lint --strict --recursive PhoneIO "PhoneIO Helper" phoneio-cli \
  Packages/PhoneIOKit/Package.swift Packages/PhoneIOKit/Sources Packages/PhoneIOKit/Tests
```

The TypeScript check needs the type declarations Claude Code writes to
`mods/claude/.claude-plugin/types/` when it loads the mod from your checkout, so load
it once first: `claude --plugin-dir mods/claude`.

Each app has UI tests, which launch it with `-uiTesting` so that the other device, the
Keychain and your home folder are replaced by stand-ins:

```sh
xcodebuild test -project PhoneIO.xcodeproj -scheme PhoneIO \
  -destination 'platform=iOS Simulator,name=iPhone 17'
xcodebuild test -project PhoneIO.xcodeproj -scheme "PhoneIO Helper" \
  -destination 'platform=macOS,arch=arm64'
```

The Mac run takes over the pointer and keyboard, and macOS asks you to allow
Automation Mode the first time.

To try calls while you sit at the Mac, start the helper with `PHONEIO_PRESENCE=away` in
its environment. It then takes you to be away with the screen locked, whatever the Mac
senses:

```sh
open --env PHONEIO_PRESENCE=away "/Applications/PhoneIO Helper.app"
```

### Continuous integration

Pushes and pull requests to `main` run three workflows, and a version tag runs a
fourth:

| Workflow | Job | Checks |
| --- | --- | --- |
| `ci.yml` | Package Tests | `swift test` with warnings as errors |
| | Build Apps | Unsigned Release builds of the phone app, the helper and `phoneio` |
| | UI Tests | Each app's UI tests, against stand-ins for the other device |
| | Claude Code Mod | `claude plugin validate` and `claude plugin test` |
| | Documentation | The package's DocC; any warning in PhoneIOKit sources fails |
| `lint.yml` | Run SwiftLint | `swiftlint lint --strict` |
| | Run swift-format | `swift format lint --strict` |
| `periphery.yml` | Run Periphery | Unused code in the three schemes |
| `release.yml` | Release | See [Releasing](#releasing) |

No job places a call, which needs real devices and keys. The TypeScript check runs only
on your Mac.

## Releasing

A release is a tag. Set `MARKETING_VERSION` on every target, add a `## <version>`
section to `CHANGELOG.md`, merge, and push a tag that is the bare version (`1.0`, not
`v1.0`) on a commit CI has passed. `release.yml` then:

- checks the tag against the project's version and the changelog;
- archives the iPhone app, uploads it to App Store Connect and attaches the build and
  the changelog's notes to the version, leaving the submission for review to you;
- archives PhoneIO Helper with Developer ID, notarizes it, packages it as a notarized
  disk image and publishes a GitHub release with that image, which is what the
  helper's **Check for Updates…** looks for.

The lanes are in `fastlane/Fastfile` (`bundle exec fastlane lanes` lists them), the App
Store listing is in `fastlane/metadata`, and signing comes from
[fastlane match](https://docs.fastlane.tools/actions/match/). The workflow needs the
`CERTIFICATES_TOKEN`, `MATCH_PASSWORD` and `SENTRY_AUTH_TOKEN` repository secrets.

## License

PhoneIO is released under the [MIT License](LICENSE). [CREDITS.md](CREDITS.md) lists
the open-source packages it is built with. To report a vulnerability, see
[SECURITY.md](SECURITY.md).

## Layout

| Path | Contents |
| --- | --- |
| `PhoneIO/` | The iPhone app |
| `PhoneIO Watch/` | The Apple Watch app, embedded in the iPhone app |
| `Handsets/` | Push registration and relay enrolment, compiled into the iPhone and watch apps |
| `PhoneIO Helper/` | The macOS menu bar app |
| `phoneio-cli/` | The command-line tool's entry point |
| `Shared/` | Crash reporting, compiled into both apps |
| `PhoneIOUITests/`, `PhoneIO HelperUITests/` | Each app's UI tests |
| `Help/` | The helper's help book |
| `Packages/PhoneIOKit/` | `PhoneIOCore` (wire types, instruction gate), `PhoneIOHelperKit` (the helper's logic), `PhoneIOCLI` (the commands), `PhoneIORelayProtocol` (what the relay and its callers share), `PhoneIORelayKit` and `PhoneIORelay` (the relay), their tests, and the relay’s `Dockerfile` and `fly.toml` |
| `mods/claude/` | The Claude Code mod |
| `mods/codex/` | Notes on the Codex hook |
| `Scripts/` | Build phases (`embed-mod.sh`, `build-help-book.sh`) and release steps (`make-dmg.sh`, `release-notes.sh`, `check-release-tag.sh`) |
| `fastlane/` | Release lanes and the App Store listing |
| `docs/` | The website: privacy policy and support |
| `.github/workflows/` | CI, linters, Periphery and the release |
