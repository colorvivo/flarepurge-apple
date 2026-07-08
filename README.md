# FlarePurge for Apple (macOS & iOS)

**FlarePurge** is a focused, native Apple app for purging Cloudflare cache — nothing more, nothing less. One universal SwiftUI app for **iPhone, iPad and Mac**: clear your cache in a click, without opening a browser or the Cloudflare dashboard.

No analytics, no tracking, no third-party SDKs. The only outbound requests go to `api.cloudflare.com` and to `flarepurge.com/status.json` (a remote kill switch). Your API tokens live in the Keychain, never in a config file.

> **Download pre-built versions from [flarepurge.com](https://flarepurge.com)** — the
> website links to the current App Store listing. You don't need to compile anything
> to use FlarePurge.
>
> Part of the FlarePurge family, all open source under MIT:
> **[Windows](https://github.com/colorvivo/flarepurge-windows)** ·
> **[Android](https://github.com/colorvivo/flarepurge-android)** · Apple (this repo).

## Screenshots

### iPhone
|  |  |
|---|---|
| ![Zones](docs/screenshots/ios-01-zones.png) | ![Zone detail](docs/screenshots/ios-02-zone-detail.png) |

### Mac
|  |  |
|---|---|
| ![Zones](docs/screenshots/mac-01-zones.png) | ![Settings](docs/screenshots/mac-02-settings.png) |

## Features

- **Purge everything** — clear a zone's entire cache in one click.
- **Selective purge** — by URL (batched automatically) or by host.
- **Multi-account** — add several API tokens, switch between them, automatic grouping
  when a token spans multiple Cloudflare accounts.
- **Favorites** with bulk purge, and per-account "purge all zones".
- **Session history** with timestamp, result and purge ID.
- **Mac menu bar item** (`NSStatusItem`) for quick-purge, plus keyboard shortcuts
  (⌘P, ⌘F, ⌘1–9).
- **Adaptive navigation** — TabBar on iPhone, `NavigationSplitView` sidebar on iPad and Mac.
- Live theme, localization (ES + EN and more), confirm-before-purge.
- **Accessibility first** — VoiceOver labels, Dynamic Type, Reduce Motion, WCAG AA contrast.

## Security

- API tokens stored in the **Keychain** (App Group shared, non-synced by default,
  optional iCloud sync in Settings).
- **Certificate pinning** (SPKI SHA-256) against `api.cloudflare.com`.
- Optional biometric lock (Face ID / Touch ID / Optic ID).
- Use a scoped **Cloudflare API token** with only *Cache Purge* permissions — never
  your Global API Key.

## Stack

- **SwiftUI**, targeting **iOS 17+** and **macOS 13+ (Ventura)**. Universal app
  (iPhone + iPad + Mac).
- `@Observable` view models, `async/await` networking on `URLSession`, no third-party
  HTTP clients.
- **CloudflareKit** — a local Swift Package (`CloudflareKit/`) with the API client,
  typed errors, Keychain, and the zone/cache services.
- Tests: XCTest + `MockURLProtocol` + snapshot testing.

## Project layout

```
flarepurge-apple/
├── project.yml            # XcodeGen project spec (the .xcodeproj is generated)
├── CloudflareKit/         # Local Swift Package — API client, models, services
├── FlarePurge/            # The SwiftUI app (iOS + macOS)
├── FlarePurgeTests/       # Unit tests
└── FlarePurgeUITests/     # UI tests
```

## Build

Requires **macOS** with **Xcode 15+** and [XcodeGen](https://github.com/yonaskolb/XcodeGen)
(`brew install xcodegen`).

```bash
git clone https://github.com/colorvivo/flarepurge-apple.git
cd flarepurge-apple

# Generate the Xcode project from project.yml
xcodegen generate

# Build & test CloudflareKit in isolation
cd CloudflareKit && swift test && cd ..

# Or open the app in Xcode
open FlarePurge.xcodeproj
```

Signing uses automatic code signing; set your own Development Team in Xcode (the
committed `DEVELOPMENT_TEAM` is Color Vivo's and is only used for official builds).

## Contributing

Contributions are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md). FlarePurge stays
deliberately narrow: **it only purges cache.** DNS, WAF, analytics and other Cloudflare
features are out of scope by design.

## License

Released under the [MIT License](LICENSE). Copyright © 2026 Color Vivo Internet, SL.

Cloudflare is a trademark of Cloudflare, Inc. FlarePurge is an independent project and is not affiliated with or endorsed by Cloudflare, Inc.
