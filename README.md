# FlarePurge for Apple (macOS & iOS)

**FlarePurge** is a focused, native Apple app for purging Cloudflare cache — nothing more, nothing less. One universal SwiftUI app for **iPhone, iPad and Mac**: clear your cache in a click, without opening a browser or the Cloudflare dashboard.

No analytics, no tracking, no third-party SDKs. Outbound requests go only to `api.cloudflare.com`, to `flarepurge.com/status.json` (a remote kill switch for certificate pinning) and, for favorites sync, to your own iCloud private database. Your API tokens live in the Keychain, never in a config file.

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
- **Session history** (kept in memory while the app runs) with timestamp, result and
  purge ID.
- **Favorites sync** across your devices through your own iCloud private database
  (App Store builds; only zone IDs are synced).
- **Adaptive navigation** — TabBar on iPhone, `NavigationSplitView` sidebar on iPad and Mac.
- **Mac** — sortable zone table, ⌘F to search, ⌘, for Settings.
- Live theme, localization (ES + EN and more), confirm-before-purge.
- **Accessibility first** — VoiceOver labels, Dynamic Type, Reduce Motion, WCAG AA contrast.

## Security

- API tokens stored only in the **Keychain** and never synced to iCloud (no setting to
  sync them). On iPhone and iPad they are device-only (`AfterFirstUnlockThisDeviceOnly`).
- **Certificate pinning** (SPKI SHA-256) against `api.cloudflare.com`, with a remote
  kill switch for CA emergencies.
- No app lock: the app relies on your device's own lock screen.
- Use a scoped **Cloudflare API token** with only *Zone · Read* and *Cache Purge*
  permissions — never your Global API Key.

See [SECURITY.md](SECURITY.md) for the full scope and how to report a vulnerability.

## Stack

- **SwiftUI**, targeting **iOS 17+** and **macOS 14+ (Sonoma)**. Universal app
  (iPhone + iPad + Mac).
- `@Observable` view models, `async/await` networking on `URLSession`, no third-party
  HTTP clients.
- **CloudflareKit** — a local Swift Package (`CloudflareKit/`) with the API client,
  typed errors, Keychain, and the zone/cache services.
- Tests: XCTest + `MockURLProtocol`.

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

## More from Color Vivo

FlarePurge is built by [Color Vivo Internet, SL](https://www.colorvivo.com). We make a small family of privacy-first tools — several of them open source. Try them, use them, and contribute to the open ones:

| Project | What it is |
|---------|------------|
| **[iSkitch](https://iskitch.com)** | Capture, annotate and share screenshots on macOS in one click. *(Mac App Store)* |
| **[ImageForge](https://imageforge.info)** | Lossless image compression on macOS, 100% on-device — nothing uploaded. *(free + Pro)* |
| **[MboxShell](https://github.com/dcarrero/mboxshell)** | Fast Rust terminal viewer for huge MBOX files (Gmail Takeout, 50 GB+) without loading them into memory. *(open source)* |
| **[Mbox Viewer](https://mboxviewer.net)** | Open, read and search MBOX & EML files of any size on Mac & Windows, fully offline. *(free up to 500 MB)* |
| **[Online Mbox Viewer](https://onlinemboxviewer.com)** | Read MBOX & EML archives right in your browser — nothing is uploaded. *(open source, free)* |
| **[DocProtect](https://docprotect.net)** | Watermark and redact sensitive documents before sharing; all processing on-device. *(free for personal use)* |
| **[files.co](https://files.co)** | 20 PDF tools that run entirely in your browser — edit PDFs, upload nothing. *(free)* |
| **[reader.me](https://reader.me)** | Free in-browser PDF toolkit — merge, split, convert, OCR and sign, all on your device. *(free)* |
| **[LocalKeep](https://localkeep.net)** | On-device AI to summarize, extract and rewrite text with zero network requests. *(free)* |
| **[DNSgratis](https://dnsgratis.com)** | A free guide to the best public DNS servers, with setup guides and comparisons. *(free)* |

## License

Released under the [MIT License](LICENSE). Copyright © 2026 Color Vivo Internet, SL.

Cloudflare is a trademark of Cloudflare, Inc. FlarePurge is an independent project and is not affiliated with or endorsed by Cloudflare, Inc.
