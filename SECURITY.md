# Security Policy

## Scope

CryptoTracker is an offline demonstration app. It makes **no network requests**, has **no
backend**, requires **no credentials or API keys**, and stores no personal information.
Market data is bundled JSON, and price movement is simulated locally.

That keeps the realistic attack surface small, but the project is still open source and
compiled by other people, so reports are welcome.

## Supported versions

The `main` branch is the only supported version.

## Reporting a vulnerability

Please **do not** open a public issue for a security problem.

Instead, use GitHub's private vulnerability reporting (**Security → Report a vulnerability**
on the repository), or contact the maintainer directly.

Please include:

- A description of the issue and why it matters
- Steps to reproduce, or a proof of concept
- The affected version, Xcode version and iOS version
- Any suggested fix, if you have one

You can expect an acknowledgement within a few days, and an update on the assessment once
the report has been reviewed. If a fix is needed, it will be released on `main` and noted
in [CHANGELOG.md](CHANGELOG.md) with credit to the reporter unless you prefer otherwise.

## Things that are not vulnerabilities here

- Simulated prices being unrealistic — they are random by design.
- The absence of authentication — there is nothing to authenticate against.
- Locally readable app data — the watchlist and holdings are ordinary on-device SwiftData
  records with no sensitive content.
