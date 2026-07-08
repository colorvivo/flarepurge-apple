import Foundation
import SwiftUI
import CloudflareKit

/// In-memory zone cache used by DemoMode so screenshot tests work even
/// when the simulator has no App Group entitlement (which makes the real
/// `FileZoneCache` disabled).
final class InMemoryZoneCache: ZoneCaching, @unchecked Sendable {
    private let lock = NSLock()
    private var buckets: [String: CachedZones] = [:]

    func load(accountID: String) -> CachedZones? {
        lock.lock(); defer { lock.unlock() }
        return buckets[accountID]
    }

    func save(accountID: String, zones: [Zone]) throws {
        lock.lock(); defer { lock.unlock() }
        buckets[accountID] = CachedZones(zones: zones, fetchedAt: Date())
    }

    func invalidate(accountID: String) {
        lock.lock(); defer { lock.unlock() }
        buckets.removeValue(forKey: accountID)
    }
}

/// No-op zone service for demo mode — returns the demo fixtures on
/// fetch so the view model's background refresh doesn't hit the network.
struct DemoZoneService: ZoneServicing {
    func fetchAllZones(accountID: String?) async throws -> [Zone] {
        DemoMode.zones
    }

    func fetchZones(accountID: String?, page: Int, perPage: Int) async throws -> (zones: [Zone], info: ResultInfo?) {
        (DemoMode.zones, nil)
    }
}

/// Screenshot/demo mode — when the app launches with `-FPDemoMode 1`
/// it bypasses Keychain + network and seeds an in-memory fixture
/// account + zones. Used exclusively by `FlarePurgeUITests` to drive
/// App Store screenshots without requiring real credentials.
///
/// Never enabled in production builds: the flag is a launch-arg boolean
/// and no UI can flip it. The flag does NOT persist.
enum DemoMode {
    /// `true` when `-FPDemoMode 1` is in the launch args (or env var
    /// `FP_DEMO_MODE=1`). Check at startup only — do not cache.
    static var isEnabled: Bool {
        if CommandLine.arguments.contains(where: { $0 == "-FPDemoMode" }) {
            // Match the next-arg value if present, default to true on bare flag.
            if let idx = CommandLine.arguments.firstIndex(of: "-FPDemoMode"),
               idx + 1 < CommandLine.arguments.count {
                let value = CommandLine.arguments[idx + 1]
                return value == "1" || value.lowercased() == "true" || value.lowercased() == "yes"
            }
            return true
        }
        return ProcessInfo.processInfo.environment["FP_DEMO_MODE"] == "1"
    }

    static let accountID = "demo-account-cv"
    static let accountCloudflareID = "colorvivodemo1234567890abcdef"
    static let accountLabel = "colorvivo"

    /// Optional override for appearance when capturing screenshots. Tries
    /// three inputs in order (most reliable first):
    ///   1. A tiny marker file at `/tmp/flarepurge-demo-appearance`
    ///      containing "light" or "dark". The screenshot driver writes it
    ///      before each `xcodebuild test` invocation — rock solid because
    ///      xcodebuild's env-var plumbing sometimes strips custom keys.
    ///   2. Env var `FP_APPEARANCE` (propagated when it survives).
    ///   3. Launch arg `-FPDemoAppearance light|dark`.
    ///
    /// When none is set the app follows the system appearance.
    static var forcedAppearance: ColorScheme? {
        if let raw = try? String(contentsOfFile: "/tmp/flarepurge-demo-appearance",
                                 encoding: .utf8) {
            switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "light": return .light
            case "dark":  return .dark
            default:      break
            }
        }
        if let env = ProcessInfo.processInfo.environment["FP_APPEARANCE"] {
            switch env.lowercased() {
            case "light": return .light
            case "dark":  return .dark
            default:      break
            }
        }
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "-FPDemoAppearance"),
           idx + 1 < args.count {
            switch args[idx + 1].lowercased() {
            case "light": return .light
            case "dark":  return .dark
            default:      break
            }
        }
        return nil
    }

    static var storedAccount: StoredAccount {
        StoredAccount(
            id: accountID,
            cloudflareAccountID: accountCloudflareID,
            label: accountLabel,
            tokenKeychainAccount: "demo-token",
            addedAt: Calendar.current.date(byAdding: .month, value: -7, to: Date()) ?? Date()
        )
    }

    /// Deterministic zone fixtures — realistic Color Vivo-style domains.
    /// Match what screenshots should show; order stable for reproducible tests.
    static var zones: [Zone] {
        let mar2024 = isoDate("2024-03-14T10:00:00Z")
        let aug2023 = isoDate("2023-08-02T09:30:00Z")
        let nov2024 = isoDate("2024-11-18T12:15:00Z")
        let feb2025 = isoDate("2025-02-05T08:00:00Z")
        return [
            Zone(id: "cv01colorvivocom", name: "colorvivo.com",
                 status: "active", nameServers: ["cara.ns.cloudflare.com", "nick.ns.cloudflare.com"],
                 accountID: accountCloudflareID, accountName: accountLabel,
                 planName: "Pro", createdOn: mar2024),
            Zone(id: "cv02flarepurgecom", name: "flarepurge.com",
                 status: "active", nameServers: ["cara.ns.cloudflare.com", "nick.ns.cloudflare.com"],
                 accountID: accountCloudflareID, accountName: accountLabel,
                 planName: "Free", createdOn: feb2025),
            Zone(id: "cv03agentreadymd", name: "agentready.md",
                 status: "active", nameServers: ["cara.ns.cloudflare.com", "nick.ns.cloudflare.com"],
                 accountID: accountCloudflareID, accountName: accountLabel,
                 planName: "Free", createdOn: feb2025),
            Zone(id: "cv04revistacloud", name: "revistacloud.com",
                 status: "active", nameServers: ["lara.ns.cloudflare.com", "mason.ns.cloudflare.com"],
                 accountID: accountCloudflareID, accountName: accountLabel,
                 planName: "Free", createdOn: mar2024),
            Zone(id: "cv05cloudnewstech", name: "cloudnews.tech",
                 status: "active", nameServers: ["cara.ns.cloudflare.com", "nick.ns.cloudflare.com"],
                 accountID: accountCloudflareID, accountName: accountLabel,
                 planName: "Pro", createdOn: aug2023),
            Zone(id: "cv06actualitecloud", name: "actualitecloud.com",
                 status: "active", nameServers: ["cara.ns.cloudflare.com", "nick.ns.cloudflare.com"],
                 accountID: accountCloudflareID, accountName: accountLabel,
                 planName: "Free", createdOn: nov2024),
            Zone(id: "cv07passwordes", name: "password.es",
                 status: "active", nameServers: ["kia.ns.cloudflare.com", "walt.ns.cloudflare.com"],
                 accountID: accountCloudflareID, accountName: accountLabel,
                 planName: "Free", createdOn: feb2025),
            Zone(id: "cv08spyonwebnet", name: "spyonweb.net",
                 status: "active", nameServers: ["cara.ns.cloudflare.com", "nick.ns.cloudflare.com"],
                 accountID: accountCloudflareID, accountName: accountLabel,
                 planName: "Free", createdOn: aug2023),
            Zone(id: "cv09noticiasmadrid", name: "noticias.madrid",
                 status: "active", nameServers: ["cara.ns.cloudflare.com", "nick.ns.cloudflare.com"],
                 accountID: accountCloudflareID, accountName: accountLabel,
                 planName: "Free", createdOn: mar2024),
        ]
    }

    /// Zone IDs seeded as favorites.
    static let favoriteIDs: [String] = [
        "cv01colorvivocom",
        "cv02flarepurgecom",
        "cv04revistacloud",
    ]

    private static func isoDate(_ raw: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: raw)
    }
}
