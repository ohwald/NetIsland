# Security policy

## Reporting a vulnerability

Please report security vulnerabilities privately through GitHub's private
vulnerability reporting: open the repository's **Security** tab and click
**Report a vulnerability** (or use
`https://github.com/ohwald/NetIsland/security/advisories/new`).

Do not open a public issue for an unpatched vulnerability, especially
anything related to the update mechanism or code signing.

In scope examples:

- Bypassing the Ed25519 manifest signature, SHA-256 check, host pinning or
  code-signature verification in the updater (`Sources/NetIslandKit/Updater/`).
- A way to trick NetIsland into executing or installing untrusted code.
- Sensitive local data leaking from the app without user action.

## Ordinary bugs and crashes

For regular crashes or functional bugs, please use public
[GitHub Issues](https://github.com/ohwald/NetIsland/issues). Diagnostic
reports you attach are visible to everyone, so review them for personal
information (such as local usernames or IP addresses) before posting.

## Supported versions

Only the latest release is supported. The current signing key's public half
is compiled into the app; updates are only offered when strictly newer.
