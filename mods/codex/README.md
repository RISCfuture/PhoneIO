# Codex integration

There is no Codex plugin, and this folder holds no code. PhoneIO reaches Codex with a
command hook that reports to PhoneIO Helper, and answers it with `codex queue`.

## What `phoneio install` adds

`phoneio install` edits `~/.codex/hooks.json`. It shows the change as a diff and writes
it only when you approve (or when you pass `--yes`). `--skip-codex` leaves the file
alone.

It appends one hook, with a three-second timeout, to each of these events, and keeps
the hooks already there:

- `SessionStart`
- `UserPromptSubmit`
- `Stop`
- `Interrupt`
- `SessionEnd`

The hook is a single command:

```sh
/bin/sh -c '[ -n "$PHONEIO_FORK" ] || /usr/bin/curl -s -m 1 -o /dev/null -H "Content-Type: application/json" --unix-socket "$HOME/.phoneio/helper.sock" --data-binary @- http://phoneio/codex/hooks || true'
```

It posts the event Codex writes to the hook's standard input to the helper, over the
helper's Unix socket. It always succeeds, so Codex carries on when the helper isn't
running. `PHONEIO_FORK` marks the tool-less copy of a session that the helper makes to
ask it a question during a call, so that the copy isn't reported as a session.

The command is defined in
[`Installer.swift`](../../Packages/PhoneIOKit/Sources/PhoneIOHelperKit/Installation/Installer.swift).

## Trust the hooks

Codex runs a hook only after you trust it. After installing, run `/hooks` in Codex and
trust the PhoneIO hooks.

## Remove the hooks

```sh
phoneio uninstall
```

This removes the PhoneIO hook from `~/.codex/hooks.json`, leaving your other hooks, and
also removes the Claude Code mod. It shows the diff and asks first.

## How a reply reaches Codex

The helper runs:

```sh
codex queue --thread=<session id> --message=<instruction>
```

Codex starts a turn with the message once the session is idle. The helper looks for
`codex` on its `PATH`, then in `/opt/homebrew/bin` and `/usr/local/bin`.

To try it without a phone:

```sh
phoneio sessions
phoneio reply --session codex:<id> "Run the tests again."
```

## What Codex sessions don't get

The hook reports finished turns only. A Codex session that stops to ask a
multiple-choice question isn't reported until its turn ends, so PhoneIO can't answer
that question for you; Claude Code sessions report theirs through the mod.
