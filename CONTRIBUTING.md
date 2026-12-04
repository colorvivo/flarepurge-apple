# Contributing to FlarePurge for Apple

Thanks for your interest in improving FlarePurge! This document covers how to build,
what we accept, and how to submit changes.

## How this repository works

FlarePurge is developed in a **private core repository** and published here as the
public, MIT-licensed edition. That keeps the app consistent across every platform
(macOS / iOS, plus Windows and Android) and lets us ship coordinated releases.

What this means for you as a contributor:

- **Issues are very welcome here** — bug reports, feature ideas (within scope) and
  translation fixes. This is the right place to report anything.
- **Pull requests are welcome too.** When we accept one, the change is applied to the
  core and then published back here. In some cases we may re-implement your change in
  the core to keep the platforms aligned — you will always be credited, and the PR
  thread will explain what happened.
- The public repository is a faithful mirror of the core: **it may be updated with a
  squashed "sync" commit** rather than merging your branch directly. This is normal
  and does not mean your contribution was ignored.

## Scope — one job, done well

FlarePurge exists to **purge Cloudflare cache** and nothing else. Please keep this in
mind before opening a feature request or PR:

- ✅ In scope: anything that makes cache purging faster, clearer, safer, or more
  accessible; bug fixes; translations; tests; performance.
- ❌ Out of scope: DNS management, WAF rules, analytics dashboards, page rules, or any
  other Cloudflare feature. Those belong in different tools.

PRs that broaden the app beyond cache purging will be declined regardless of quality —
it's a product decision, not a comment on your work.

## Development setup

You need **macOS** with:

- **Xcode 15+**
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

```bash
git clone https://github.com/colorvivo/flarepurge-apple.git
cd flarepurge-apple
xcodegen generate
cd CloudflareKit && swift test    # the package builds cross-platform
```

The `.xcodeproj` is **generated** from `project.yml` — never edit it by hand, and don't
commit it. `project.yml` is a small entry point: shared settings, targets and packages
live in `project.base.yml`, so that is the file to change in almost every case. Then
re-run `xcodegen generate`.

## The edition seam (`EditionKit` / `EditionStub`)

The app imports a module called `Edition` and only talks to it through the
`EditionKit` protocols. This repository links `EditionStub`, the free edition; the store
builds link an optional proprietary module with the same name (see "FlarePurge Pro" in
the README). Changes to `EditionKit` are welcome only if:

- `EditionStub` still compiles and still adds nothing (free, no contributions);
- they describe **extension points** (a place in the UI, a permission, a piece of state),
  never a specific paid feature;
- they add no store SDKs, product identifiers or prices.

## Coding conventions

- **Swift 5.9+, SwiftUI**. AppKit only where Apple requires it (`NSStatusItem`, some key
  equivalents).
- `@Observable` (iOS 17+) for view models — no `@ObservableObject` / `@Published`.
- `async/await` for all networking on `URLSession` — no Combine, no callbacks, no
  Alamofire.
- Map all networking failures to the typed `CloudflareAPIError`. Never surface raw
  `URLError` / decoding errors to the UI.
- `String(localized:)` for all user-facing text — localize ES + EN.
- **No analytics, no tracking, no third-party telemetry SDKs.** This is a hard rule.
- **Accessibility is not optional:** VoiceOver labels on icon-only controls, 44pt
  targets, Dynamic Type, Reduce Motion, WCAG AA contrast.
- Add or update tests (XCTest + `MockURLProtocol`) for any behavior change.

## Translations

User-facing strings are localized with `String(localized:)` and the `.xcstrings`
catalogs. Native-speaker corrections and new locales are very welcome — one locale per
PR keeps review easy.

## Submitting a PR

1. Fork and branch from `main`.
2. Keep changes focused; one concern per PR.
3. Ensure `swift test` (CloudflareKit) and the app tests pass.
4. Describe the *why*, not just the *what*, in the PR body.

## Reporting bugs

Open an issue with: what you did, what you expected, what happened, your OS version
(macOS/iOS) and the app version (Settings → About). Never paste a real Cloudflare API
token into an issue.

## Security

Found a security issue? Please **do not** open a public issue — see
[SECURITY.md](SECURITY.md).

## License

By contributing, you agree that your contributions are licensed under the
[MIT License](LICENSE) (*inbound = outbound*). Accepted contributions are published here
and may also ship in the store builds of FlarePurge, including the editions that offer
FlarePurge Pro.
