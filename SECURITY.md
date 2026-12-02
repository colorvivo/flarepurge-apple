# Security Policy

FlarePurge handles Cloudflare API tokens, so we take security seriously. Thank you
for helping keep users safe.

## Supported versions

Security fixes are provided for the **latest released version** of FlarePurge for
Apple platforms. Older versions are not patched — please update to the current release
available from [flarepurge.com](https://flarepurge.com).

## Reporting a vulnerability

**Please do not open a public issue for security vulnerabilities.**

Report privately through either channel:

- **GitHub Security Advisories** — go to the **Security** tab of this repository and
  choose **"Report a vulnerability"** (private vulnerability reporting). This is the
  preferred channel.
- **Website contact** — use the contact channel at
  [flarepurge.com](https://flarepurge.com) if you cannot use GitHub.

Please include: a description of the issue, steps to reproduce, the affected version
(Settings → About), your OS version, and any relevant logs — **with all Cloudflare API
tokens redacted.**

We aim to acknowledge reports within a few business days and to coordinate a fix and
disclosure timeline with you.

## Scope

The most sensitive areas of the app, and the ones we care most about, are:

- **Token storage** — API tokens are kept only in the system **Keychain**, with iCloud
  Keychain sync **disabled** (`synchronizable = false`); there is no setting to sync
  tokens. On iPhone and iPad they use `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`.
  Reports of tokens leaking to disk, logs, crash dumps, the pasteboard, backups or
  iCloud are high priority.
- **Certificate pinning** — the app pins the SPKI SHA-256 of the intermediate CAs of
  `api.cloudflare.com`. Reports of pin bypass or downgrade are in scope.
- **Remote pinning kill switch** — `flarepurge.com/status.json` can turn pinning off
  for emergencies (a Cloudflare CA change). Ways to turn pinning off without that file
  are in scope.
- **Network egress** — by design the app contacts only `api.cloudflare.com`,
  `flarepurge.com/status.json` and, for favorites sync in App Store builds, Apple's
  iCloud (CloudKit private database). Any other outbound connection is a valid report.

FlarePurge has **no app lock** (no Face ID / Touch ID gate): anyone who can use your
unlocked device can use the app. Protect the device itself.

## Our security guarantees

- **No analytics, no tracking, no telemetry, no crash reporters, no third-party SDKs.**
  The app has no third-party dependencies at all.
- API tokens are never written to disk in plain text and are never transmitted anywhere
  except Cloudflare's own API (`api.cloudflare.com`).
- The only data synced to iCloud is your list of **favorite zone IDs** (with the date
  each was added), in your own CloudKit private database. Tokens, account labels and
  zone names are never synced.
- Use a **scoped Cloudflare API token** (*Zone · Read* and *Cache Purge* only) — never your Global API
  Key. FlarePurge never asks for it.

## A note on how fixes ship

FlarePurge is developed in a private core repository and mirrored here as the public,
MIT-licensed edition. Accepted security fixes are applied to the core and then
published to this repository as part of the next release. This lets us patch every
platform (macOS, iOS, Windows, Android) consistently.
