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

/// In-memory account list for demo mode, so a screenshot run never writes
/// the demo account into the real App Group defaults (UX audit 2026-12, R-0).
final class VolatileAccountStore: AccountStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var accounts: [StoredAccount] = []
    private var activeID: String?

    func loadAccounts() throws -> [StoredAccount] {
        lock.lock(); defer { lock.unlock() }
        return accounts
    }

    func saveAccounts(_ accounts: [StoredAccount]) throws {
        lock.lock(); defer { lock.unlock() }
        self.accounts = accounts
    }

    func activeAccountID() -> String? {
        lock.lock(); defer { lock.unlock() }
        return activeID
    }

    func setActiveAccountID(_ id: String?) {
        lock.lock(); defer { lock.unlock() }
        activeID = id
    }
}

/// `UserDefaults` that only lives in memory, for demo mode and tests.
///
/// A named suite can't be cleaned up without leaving a file behind: after
/// `removePersistentDomain(forName:)` (or deleting the plist) `cfprefsd`
/// still writes an empty `<suite>.plist` into ~/Library/Preferences. This
/// subclass overrides the primitive accessors every typed getter and setter
/// goes through (`object(forKey:)`, `set(_:forKey:)`, `removeObject(forKey:)`),
/// so nothing reaches the preferences daemon. Reads never fall back to the
/// app's own defaults either.
final class VolatileUserDefaults: UserDefaults {
    private let lock = NSLock()
    private var values: [String: Any] = [:]

    init() {
        // `nil` = the app's own domain, which is never written: every write
        // stays in `values`.
        super.init(suiteName: nil)!
    }

    override func object(forKey defaultName: String) -> Any? {
        lock.lock(); defer { lock.unlock() }
        return values[defaultName]
    }

    override func set(_ value: Any?, forKey defaultName: String) {
        lock.lock(); defer { lock.unlock() }
        values[defaultName] = value
    }

    override func removeObject(forKey defaultName: String) {
        lock.lock(); defer { lock.unlock() }
        values[defaultName] = nil
    }

    override func dictionaryRepresentation() -> [String: Any] {
        lock.lock(); defer { lock.unlock() }
        return values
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

/// Answers purges in demo runs without the network: every purge is
/// accepted after a short pause. With `-FPDemoRateLimit <seconds>` (Debug
/// only) the first purge of the launch hits Cloudflare's rate limit with that
/// `Retry-After`, so the wait countdown can be seen and captured.
final class DemoPurgeClient: APIClientProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var pendingRateLimit: TimeInterval? = DemoMode.rateLimitSeconds

    func get<T: Decodable & Sendable>(_ path: String, queryItems: [URLQueryItem]) async throws -> APIResponse<T> {
        throw CloudflareAPIError.networkUnavailable
    }

    func post<Body: Encodable & Sendable, T: Decodable & Sendable>(_ path: String, body: Body) async throws -> APIResponse<T> {
        let data = try await postData(path, json: Data(), retryingRateLimits: true)
        return try JSONDecoder().decode(APIResponse<T>.self, from: data)
    }

    func postData(_ path: String, json body: Data, retryingRateLimits: Bool) async throws -> Data {
        try await Task.sleep(for: .milliseconds(400))
        if let seconds = takeRateLimit() {
            throw CloudflareAPIError.rateLimited(retryAfter: seconds)
        }
        return Data(#"{"success":true,"errors":[],"messages":[],"result":{"id":"demo-purge"}}"#.utf8)
    }

    private func takeRateLimit() -> TimeInterval? {
        lock.lock()
        defer { lock.unlock() }
        let value = pendingRateLimit
        pendingRateLimit = nil
        return value
    }
}

/// Screenshot/demo mode — when the app launches with `-FPDemoMode 1`
/// it bypasses Keychain + network and seeds an in-memory fixture
/// account + zones. Used exclusively by `FlarePurgeUITests` to drive
/// App Store screenshots without requiring real credentials.
///
/// Never enabled in Release builds: everything below is compiled only in
/// Debug or when the `FP_SCREENSHOTS` compilation condition is set (security
/// audit 2026-12, B-04). In Release, `isEnabled` is always `false` and
/// `forcedAppearance` always `nil`, whatever the launch arguments, environment
/// or `/tmp` marker say. The flag does NOT persist.
enum DemoMode {
    /// `true` when `-FPDemoMode 1` is in the launch args (or env var
    /// `FP_DEMO_MODE=1`). Check at startup only — do not cache.
    static var isEnabled: Bool {
        #if DEBUG || FP_SCREENSHOTS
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
        #else
        return false
        #endif
    }

    /// `-FPDemoRateLimit <seconds>`: the first demo purge is rate limited
    /// for that long. Debug only, like the rest of demo mode.
    static var rateLimitSeconds: TimeInterval? {
        #if DEBUG || FP_SCREENSHOTS
        guard isEnabled,
              let idx = CommandLine.arguments.firstIndex(of: "-FPDemoRateLimit"),
              idx + 1 < CommandLine.arguments.count,
              let seconds = TimeInterval(CommandLine.arguments[idx + 1]), seconds > 0
        else { return nil }
        return seconds
        #else
        return nil
        #endif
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
        #if DEBUG || FP_SCREENSHOTS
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
        #else
        return nil
        #endif
    }

    /// Mac UI tests only: `-FPDemoLayout compact` together with demo mode
    /// shows the compact layout (tab view and zone list, with the floating
    /// "Purge favorites" button), which a Mac window never resolves to on its
    /// own. Debug only, like the rest of demo mode; `nil` otherwise.
    static let forcedLayout: LayoutStyle? = {
        #if DEBUG || FP_SCREENSHOTS
        guard isEnabled,
              let idx = CommandLine.arguments.firstIndex(of: "-FPDemoLayout"),
              idx + 1 < CommandLine.arguments.count
        else { return nil }
        switch CommandLine.arguments[idx + 1].lowercased() {
        case "compact": return .compact
        case "regular": return .regular
        default: return nil
        }
        #else
        return nil
        #endif
    }()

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
        baseZones.map { zone in
            guard zone.id == "cv02flarepurgecom", let end = developmentModeEnd else { return zone }
            return Zone(id: zone.id, name: zone.name, status: zone.status, nameServers: zone.nameServers,
                        accountID: zone.accountID, accountName: zone.accountName,
                        planName: zone.planName, createdOn: zone.createdOn,
                        developmentModeEndsAt: end)
        }
    }

    /// `-FPDemoDevelopmentMode 1` (Debug only): flarepurge.com shows
    /// Development Mode on with 2 h 10 min left, for screenshots. Off by
    /// default so the store screenshots don't change.
    private static var developmentModeEnd: Date? {
        #if DEBUG || FP_SCREENSHOTS
        guard isEnabled,
              let idx = CommandLine.arguments.firstIndex(of: "-FPDemoDevelopmentMode"),
              idx + 1 < CommandLine.arguments.count,
              CommandLine.arguments[idx + 1] == "1"
        else { return nil }
        return Date().addingTimeInterval(2 * 3600 + 10 * 60 + 30)
        #else
        return nil
        #endif
    }

    private static var baseZones: [Zone] {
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

    /// Local-only favorites seeded with `favoriteIDs`, kept in memory so the
    /// screenshots always start from the same favorites and a demo run writes
    /// nothing to disk. Before 1.7.4 the demo wrote its favorites over the
    /// user's real ones in the App Group suite; later, into a throwaway suite
    /// whose (empty) plist stayed in ~/Library/Preferences.
    @MainActor
    static func makeFavoritesRepository() -> FavoritesRepository {
        let defaults = VolatileUserDefaults()
        defaults.set(favoriteIDs, forKey: FavoritesRepository.storageKey)
        return FavoritesRepository(local: defaults, cloud: nil)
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
