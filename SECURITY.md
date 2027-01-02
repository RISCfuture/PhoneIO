# Security policy

## Supported versions

Security fixes go into the latest release. Update the iPhone app from the App Store, and
PhoneIO Helper through the app or from the
[releases page](https://github.com/RISCfuture/PhoneIO/releases/latest).

## Reporting a vulnerability

Please report a vulnerability privately rather than in a public issue. Use GitHub's
[private vulnerability reporting](https://github.com/RISCfuture/PhoneIO/security/advisories/new)
for this repository.

Include the app versions, your macOS and iOS versions and the steps to reproduce. Please don't
attach an API key, a push key, a relay grant, a pairing code or a session's contents; describe the data instead.

You can expect an acknowledgement within a week. A fix ships in a new release, and the report is
credited in the changelog unless you ask otherwise.

## Scope

Reports about what a call can read from your Mac, how it blanks out secrets, how an instruction
is judged risky, confirmed and stored before it is sent, how the phone pairs with and talks to
the Mac, how the helper stores the OpenAI and push keys in the keychain, how it checks an update
before installing it, what a crash report holds, or how the push relay (`phoneio-relay`) seals
grants, limits requests and handles what it receives are in scope.

Blanking out secrets, judging an instruction's risk and removing details from crash reports go by
patterns and words, so they are best effort and some misses are expected. A miss is still worth
reporting, especially a common wording or a common kind of key. Vulnerabilities in Claude Code,
Codex, Tailscale, Fly.io, Apple's push service or OpenAI's services belong with their makers.
