import Foundation
import Observation
import CloudflareKit
import EditionKit
// The only place in the app that imports the linked edition: the project spec
// decides whether `Edition` is the free stub or another package.
import Edition

struct ZoneCommandRequest: Equatable {
    enum Action: Equatable {
        case purgeEverything
        case selectivePurge
    }

    let id = UUID()
    let zoneID: String
    let action: Action
    let createdAt = Date()

    /// A request nobody picked up quickly (the detail of that zone wasn't on
    /// screen) must not pop a confirmation up minutes later.
    var isStale: Bool { Date().timeIntervalSince(createdAt) > 3 }
}

@Observable
@MainActor
final class AppState {
    enum AuthStatus: Equatable {
        case unauthenticated
        case authenticating
        case authenticated(StoredAccount)
        case failed(String)
    }

    enum NetworkStatus: Equatable {
        case online
        case offline
        case unknown
    }

    var authStatus: AuthStatus = .unauthenticated
    var activeAccount: StoredAccount?
    var accounts: [StoredAccount] = []
    var networkStatus: NetworkStatus = .unknown

    /// A purge asked for from a menu (Purge menu, ⌘1–9, menu bar extra).
    /// The zone's detail picks it up and shows its usual confirmation, so a
    /// keyboard shortcut never purges without one (U-5).
    var zoneCommand: ZoneCommandRequest?
    /// Purge sheets currently on screen. Menu shortcuts that would open
    /// another purge are disabled meanwhile, so ⌘⌫ reaches the sheet.
    var presentedPurgeSheets = 0

    /// What is shown over the main screen: a zone or a purge confirmation
    /// from a `flarepurge://` link, or a view of the edition.
    var rootSheet: RootSheet?
    /// Why the last link could not be followed, shown as an alert.
    var linkProblem: LinkProblem?

    /// Whether the API session of this launch pins `api.cloudflare.com`. Read
    /// once from the remote kill switch at launch (the same value the session
    /// is built with) so Settings can warn when pinning is off.
    let certificatePinningActive: Bool

    let keychain: KeychainProviding
    let accountStore: AccountStoring
    let apiClient: APIClientProtocol
    let authService: AuthServicing
    let zoneService: ZoneServicing
    let cacheService: CacheServicing
    let favoritesRepository: FavoritesRepository
    let zoneCache: ZoneCaching
    /// Device-local purge history, fed by `cacheService` (U-4).
    let purgeHistory: PurgeHistoryStore
    /// Purges waiting out Cloudflare's rate limit, shown as a countdown the
    /// user can cancel (`PurgeWaitBanner`) instead of failing at once.
    let purgeWaiter: PurgeRateLimitWaiter
    /// Plan of every zone seen, for the default wait when Cloudflare gives
    /// no `Retry-After` (5 a minute on Free).
    let zonePlans: ZonePlanDirectory
    /// Builds an API client bound to one account's token, for work on an
    /// account that is not the active one (U-15). Tests inject a fixed client.
    @ObservationIgnored private let accountClientFactory: (String) -> APIClientProtocol
    /// True for `-FPDemoMode` screenshot runs (Debug only). Fixed at init.
    let isDemoMode: Bool
    /// The linked edition (the free stub in the public repository). The rest
    /// of the app reaches its extension points through this property and
    /// only knows the `EditionKit` contract.
    let edition: any EditionKit.Edition
    private let tokenCache: TokenCache
    @ObservationIgnored private var networkMonitor: NetworkMonitor?
    /// The background move of legacy keychain tokens (macOS), when this
    /// launch started it. `nil` in demo mode, with an injected keychain, on
    /// iOS and once it has succeeded on this Mac.
    @ObservationIgnored private(set) var legacyKeychainMigration: Task<Void, Never>?

    init(
        keychain: KeychainProviding? = nil,
        accountStore: AccountStoring? = nil,
        apiClient: APIClientProtocol? = nil,
        favoritesRepository: FavoritesRepository? = nil,
        zoneCache: ZoneCaching? = nil,
        purgeHistory: PurgeHistoryStore? = nil,
        edition: (any EditionKit.Edition)? = nil,
        demoMode: Bool = DemoMode.isEnabled
    ) {
        self.isDemoMode = demoMode
        self.edition = edition ?? EditionFactory.make()
        let defaults = UserDefaults(suiteName: Constants.Storage.preferencesSuiteName) ?? .standard
        // Demo/screenshot runs never touch the user's real data: accounts,
        // tokens and favorites live in memory (or in a throwaway defaults
        // suite) so a Debug run on a developer Mac or device cannot read,
        // migrate or overwrite what the App Store build stored (UX audit
        // 2026-12, R-0).
        let resolvedStore = accountStore ?? (demoMode
            ? VolatileAccountStore()
            : UserDefaultsAccountStore(defaults: defaults))
        // The demo check comes first: a demo run never builds, reads or
        // migrates the real keychain (R-0).
        let keychainSetup = Self.resolveKeychain(injected: keychain, demoMode: demoMode)
        let resolvedKeychain = keychainSetup.keychain
        #if !DEBUG
        if keychainSetup.isReal {
            // Not in Debug: on a developer Mac the Debug and App Store builds
            // share the keychain group but not the defaults suite, so a fresh
            // Debug run would wipe the App Store build's tokens. Before the
            // legacy migration below: with no accounts it wipes both keychains,
            // so there is nothing left to migrate.
            Self.cleanUpOrphanedTokensOnFirstLaunch(defaults: defaults, accountStore: resolvedStore, keychain: resolvedKeychain)
        }
        #endif
        self.keychain = resolvedKeychain
        self.accountStore = resolvedStore

        // In-memory token cache keyed by StoredAccount.id. Keeps the keychain from
        // being queried on every HTTP request (which used to spam the macOS access
        // dialog). Invalidated by AppState when an account changes.
        let tokenCache = TokenCache()
        self.tokenCache = tokenCache
        let tokenProvider: @Sendable () async -> String? = { [resolvedStore] in
            guard let activeID = resolvedStore.activeAccountID() else { return nil }
            return await Self.loadToken(accountID: activeID, store: resolvedStore,
                                        keychain: resolvedKeychain, cache: tokenCache)
        }

        let pinningActive = PinningKillSwitch.shared.pinningEnabled
        self.certificatePinningActive = pinningActive
        let session = APIClient.makeSession(pinningEnabled: pinningActive)
        // One rate limiter for every client: Cloudflare's budget is per user,
        // not per token, so per-account clients must share the backoff.
        let rateLimiter = RateLimiter()
        let resolvedClient = apiClient ?? APIClient(config: .init(
            session: session,
            rateLimiter: rateLimiter,
            tokenProvider: tokenProvider
        ))
        self.apiClient = resolvedClient
        if let apiClient {
            self.accountClientFactory = { _ in apiClient }
        } else {
            self.accountClientFactory = { [resolvedStore, resolvedKeychain, tokenCache] accountID in
                APIClient(config: .init(session: session, rateLimiter: rateLimiter, tokenProvider: {
                    await Self.loadToken(accountID: accountID, store: resolvedStore,
                                         keychain: resolvedKeychain, cache: tokenCache)
                }))
            }
        }
        self.authService = AuthService(client: resolvedClient)
        // In demo mode swap the real Cloudflare ZoneService for a fixture
        // one so background refreshes return our demo zones instead of
        // hitting the network with a fake token.
        if demoMode {
            self.zoneService = DemoZoneService()
        } else {
            self.zoneService = ZoneService(client: resolvedClient)
        }
        let history = purgeHistory ?? PurgeHistoryStore(
            fileURL: demoMode ? nil : PurgeHistoryStore.defaultFileURL())
        self.purgeHistory = history
        let waiter = PurgeRateLimitWaiter()
        self.purgeWaiter = waiter
        let plans = ZonePlanDirectory()
        self.zonePlans = plans
        let purgeClient: APIClientProtocol = demoMode ? DemoPurgeClient() : resolvedClient
        self.cacheService = HistoryRecordingCacheService(
            inner: Self.makeCacheService(client: purgeClient, waiter: waiter, plans: plans),
            recorder: Self.makeHistoryRecorder(history: history, accountLabel: { [resolvedStore] in
                guard let id = resolvedStore.activeAccountID() else { return nil }
                return (try? resolvedStore.loadAccounts())?.first(where: { $0.id == id })?.label
            })
        )
        if let favoritesRepository {
            self.favoritesRepository = favoritesRepository
        } else if demoMode {
            self.favoritesRepository = DemoMode.makeFavoritesRepository()
        } else {
            self.favoritesRepository = Self.defaultFavoritesRepository(defaults: defaults)
        }
        // In demo mode prefer the in-memory cache — the simulator typically
        // has no App Group entitlement, so FileZoneCache is a no-op there.
        if demoMode {
            self.zoneCache = zoneCache ?? InMemoryZoneCache()
        } else {
            self.zoneCache = zoneCache ?? FileZoneCache()
        }

        loadExistingSession()
        if let migrate = keychainSetup.legacyMigration, !Self.legacyKeychainMigrationStarted {
            Self.legacyKeychainMigrationStarted = true
            legacyKeychainMigration = Self.startLegacyKeychainMigration(defaults: defaults, migrate: migrate)
        }
        self.edition.start(host: self)
        if !demoMode {
            let monitor = NetworkMonitor()
            monitor.start { [weak self] online in
                self?.networkStatus = online ? .online : .offline
            }
            networkMonitor = monitor
        }
    }

    /// Reads an account's token from the in-memory cache or the keychain.
    nonisolated private static func loadToken(
        accountID: String,
        store: AccountStoring,
        keychain: KeychainProviding,
        cache: TokenCache
    ) async -> String? {
        if let cached = await cache.get(accountID: accountID) {
            return cached
        }
        guard let accounts = try? store.loadAccounts(),
              let account = accounts.first(where: { $0.id == accountID }),
              let token = try? keychain.loadToken(forAccount: account.tokenKeychainAccount)
        else {
            return nil
        }
        await cache.set(accountID: accountID, token: token)
        return token
    }

    /// The saved account whose token is `token`, if any.
    func account(withToken token: String) -> StoredAccount? {
        accounts.first { (try? keychain.loadToken(forAccount: $0.tokenKeychainAccount)) == token }
    }

    // MARK: - Token expiry

    /// Expiry of each account's token, as `/user/tokens/verify` reports it.
    /// Only tokens created with an expiry date have one.
    var tokenExpiry: [String: Date] = [:]
    static let tokenExpiryWarningDays = 14

    /// Asks Cloudflare when the active token expires. Once per account and
    /// launch; failures are ignored (the zone list reports real errors).
    func refreshTokenExpiryIfNeeded() async {
        guard !isDemoMode, let account = activeAccount, tokenExpiryChecked.insert(account.id).inserted else { return }
        do {
            let verification = try await authService.verify()
            tokenExpiry[account.id] = verification.expiresOn
        } catch {
            tokenExpiryChecked.remove(account.id)
            ErrorDisplay.log(error, operation: "token.expiry")
        }
    }
    @ObservationIgnored private var tokenExpiryChecked: Set<String> = []

    /// Days left for the active token when it expires within
    /// `tokenExpiryWarningDays`, else `nil`.
    func activeTokenDaysLeft(now: Date = Date()) -> Int? {
        guard let id = activeAccount?.id, let expiry = tokenExpiry[id] else { return nil }
        let days = Int(floor(expiry.timeIntervalSince(now) / 86_400))
        return days <= Self.tokenExpiryWarningDays ? max(days, 0) : nil
    }

    // MARK: - Per-account services (U-15)

    /// Zone service for an account, whatever the active account is.
    /// Refreshing every account no longer switches the active one behind the
    /// user's back (U-15).
    func zoneService(forAccountID accountID: String) -> ZoneServicing {
        if isDemoMode || accountID == activeAccount?.id { return zoneService }
        return ZoneService(client: accountClientFactory(accountID))
    }

    /// API client bound to an account's token (the active account's client
    /// for `nil` or the active ID).
    func apiClient(forAccountID accountID: String?) -> APIClientProtocol {
        guard let accountID, accountID != activeAccount?.id else { return apiClient }
        return accountClientFactory(accountID)
    }

    /// Cache service for an account, recorded in the history under its label.
    func cacheService(forAccountID accountID: String) -> CacheServicing {
        if isDemoMode || accountID == activeAccount?.id { return cacheService }
        let label = accounts.first(where: { $0.id == accountID })?.label
        return HistoryRecordingCacheService(
            inner: Self.makeCacheService(client: accountClientFactory(accountID), waiter: purgeWaiter, plans: zonePlans),
            recorder: Self.makeHistoryRecorder(history: purgeHistory, accountLabel: { label })
        )
    }

    // MARK: - Zone lists (U-17, A-1, P-1)

    @ObservationIgnored private(set) var zoneLists: [String: ZoneListViewModel] = [:]

    /// One zone list per account, kept for the whole session so tabs and
    /// account switches keep the loaded zones, the search and the expanded
    /// groups. Reloads follow `ZoneListViewModel.freshness`.
    func zoneList(forAccountID accountID: String) -> ZoneListViewModel {
        if let existing = zoneLists[accountID] { return existing }
        let model = ZoneListViewModel(appState: self, accountID: accountID)
        zoneLists[accountID] = model
        return model
    }

    /// The zone list of the active account.
    var activeZoneList: ZoneListViewModel? {
        activeAccount.map { zoneList(forAccountID: $0.id) }
    }

    // MARK: - History (U-4)

    /// Remembers zone names for the history. Called whenever zones load.
    func rememberZones(_ zones: [Zone]) {
        purgeHistory.rememberNames(of: zones)
        zonePlans.remember(zones)
    }

    /// A cache service whose purges wait visibly on Cloudflare's rate limit
    /// (`purgeWaiter`) instead of failing or retrying silently.
    static func makeCacheService(
        client: APIClientProtocol,
        waiter: PurgeRateLimitWaiter,
        plans: ZonePlanDirectory
    ) -> CacheService {
        CacheService(client: client, waiting: .init(
            planName: { zoneID in plans.planName(ofZone: zoneID) },
            wait: { _, seconds in try await waiter.wait(seconds) }
        ))
    }

    static func makeHistoryRecorder(
        history: PurgeHistoryStore,
        accountLabel: @escaping @Sendable @MainActor () -> String?
    ) -> @Sendable (HistoryRecordingCacheService.Record) async -> Void {
        { record in
            // A purge started from a link carries its source in the task.
            let source = PurgeSourceContext.label
            await MainActor.run {
                history.record(
                    zoneID: record.zoneID,
                    zoneName: history.knownName(of: record.zoneID),
                    accountLabel: accountLabel(),
                    kind: record.kind,
                    outcome: record.failure.map { .failed($0) } ?? .ok,
                    source: source
                )
            }
        }
    }

    private static func defaultFavoritesRepository(defaults: UserDefaults) -> FavoritesRepository {
        #if canImport(CloudKit) && !DEBUG
        // Release builds ship with the full entitlement set (iCloud Services:
        // CloudKit container), so CloudKit sync is safe to activate. Debug,
        // simulator and test runs use a minimal entitlements file that does
        // NOT declare CloudKit — attempting to initialize a CKContainer there
        // logs a "Significant issue" at best and crashes the test runner
        // at worst. Fall back to local-only for those builds.
        //
        // The CKContainer is built lazily on first favorite read/write — not
        // here — so launch never touches iCloud plumbing.
        return FavoritesRepository(local: defaults, cloudFactory: { CloudKitFavoritesDatabase() })
        #else
        return FavoritesRepository(local: defaults, cloud: nil)
        #endif
    }

    func loadExistingSession() {
        // Screenshot / demo mode — bypass Keychain + network, seed fixtures
        // so the UI has realistic data without requiring real credentials.
        if isDemoMode {
            seedDemoMode()
            return
        }
        guard let storedAccounts = try? accountStore.loadAccounts() else { return }
        self.accounts = storedAccounts
        if let activeID = accountStore.activeAccountID(),
           let account = storedAccounts.first(where: { $0.id == activeID }) {
            self.activeAccount = account
            self.authStatus = .authenticated(account)
        } else {
            self.authStatus = .unauthenticated
        }
    }

    private func seedDemoMode() {
        let demo = DemoMode.storedAccount
        self.accounts = [demo]
        self.activeAccount = demo
        self.authStatus = .authenticated(demo)
        try? accountStore.saveAccounts([demo])
        accountStore.setActiveAccountID(demo.id)
        try? zoneCache.save(accountID: demo.id, zones: DemoMode.zones)
        // Favorites come pre-seeded from `DemoMode.makeFavoritesRepository()`,
        // which writes to a throwaway suite — never the real App Group one.
    }

    func addAccount(_ account: StoredAccount) throws {
        var updated = accounts
        if let idx = updated.firstIndex(where: { $0.id == account.id }) {
            updated[idx] = account
        } else {
            updated.append(account)
        }
        try accountStore.saveAccounts(updated)
        accounts = updated
        activeAccount = account
        accountStore.setActiveAccountID(account.id)
        authStatus = .authenticated(account)
    }

    /// Switches to the saved account `accountID` with `search` already in
    /// its zone search: a URL found in another account's zones (R1) shows
    /// its zone there at once.
    func switchToAccount(id accountID: String, search: String) {
        guard let account = accounts.first(where: { $0.id == accountID }) else { return }
        zoneList(forAccountID: accountID).searchText = search
        zoneList(forAccountID: accountID).applySearchNow()
        switchToAccount(account)
    }

    func switchToAccount(_ account: StoredAccount) {
        guard accounts.contains(where: { $0.id == account.id }) else { return }
        activeAccount = account
        accountStore.setActiveAccountID(account.id)
        authStatus = .authenticated(account)
    }

    // MARK: - Keychain (M-02, R-0)

    /// The token store of a launch and, on macOS, the migration of tokens
    /// that versions before 1.8 left in the legacy login keychain.
    struct KeychainSetup {
        let keychain: KeychainProviding
        /// `true` for the real keychain of the device (not demo, not injected).
        let isReal: Bool
        let legacyMigration: (@Sendable () -> KeychainMigrator.Report)?
    }

    /// Picks the token store. Demo mode is checked before anything else and
    /// gets an in-memory store: `makeReal` is never called, so a demo run
    /// cannot read, migrate or prompt for the user's keychain (UX audit
    /// 2026-12, R-0). An injected store (tests) is used as is, unmigrated.
    static func resolveKeychain(
        injected: KeychainProviding?,
        demoMode: Bool,
        makeReal: () -> KeychainProviding & LegacyKeychainMigrating = AppState.makeRealKeychain
    ) -> KeychainSetup {
        if let injected {
            return KeychainSetup(keychain: injected, isReal: false, legacyMigration: nil)
        }
        if demoMode {
            return KeychainSetup(keychain: EphemeralKeychain(), isReal: false, legacyMigration: nil)
        }
        let real = makeReal()
        #if os(macOS)
        return KeychainSetup(keychain: real, isReal: true, legacyMigration: { real.migrateLegacyItems() })
        #else
        return KeychainSetup(keychain: real, isReal: true, legacyMigration: nil)
        #endif
    }

    /// Data protection keychain on every platform; on macOS it also reads
    /// tokens that versions before 1.8 left in the legacy file-based login
    /// keychain, until the migration has moved them (security audit 2026-12,
    /// M-02).
    nonisolated static func makeRealKeychain() -> KeychainProviding & LegacyKeychainMigrating {
        KeychainManager(options: .init(
            service: Constants.App.keychainService,
            accessGroup: Constants.App.keychainAccessGroup,
            synchronizable: false,
            useDataProtectionKeychain: true,
            legacyFallback: true
        ))
    }

    nonisolated static let legacyKeychainMigrationDoneKey = "flarepurge.legacyKeychainMigrated.v1"
    /// One migration per process, whatever the number of `AppState`s.
    private static var legacyKeychainMigrationStarted = false

    /// Runs the legacy keychain migration once, off the main actor (UX audit
    /// 2026-12, P-5): `SecItem` calls on the legacy keychain can be slow or
    /// wait on a keychain prompt, and used to run in `init`, on the main
    /// thread, on every launch. The flag is set only when every token moved;
    /// after a failure it runs again next launch. Meanwhile, and if it never
    /// succeeds, `KeychainManager`'s legacy fallback keeps the old tokens
    /// readable. Returns `nil` when it already ran.
    nonisolated static func startLegacyKeychainMigration(
        defaults: UserDefaults,
        migrate: @escaping @Sendable () -> KeychainMigrator.Report
    ) -> Task<Void, Never>? {
        guard !defaults.bool(forKey: legacyKeychainMigrationDoneKey) else { return nil }
        let flagged = UncheckedDefaults(defaults)
        return Task.detached(priority: .utility) {
            let report = migrate()
            if report.failed == 0 {
                flagged.defaults.set(true, forKey: legacyKeychainMigrationDoneKey)
            }
        }
    }

    static let orphanCleanupDoneKey = "flarepurge.keychainOrphanCleanupDone.v1"

    /// First-launch sentinel (security audit 2026-12, B-05). The keychain
    /// survives an uninstall but the App Group defaults do not, so after a
    /// reinstall old `cfToken-<UUID>` items would sit in the keychain with no
    /// account pointing at them. On the first launch without the sentinel and
    /// without accounts, delete every token of our service. If the account
    /// list cannot be read or the wipe fails, nothing is marked done and the
    /// check runs again next launch.
    static func cleanUpOrphanedTokensOnFirstLaunch(
        defaults: UserDefaults,
        accountStore: AccountStoring,
        keychain: KeychainProviding
    ) {
        guard !defaults.bool(forKey: orphanCleanupDoneKey) else { return }
        guard let accounts = try? accountStore.loadAccounts() else { return }
        if accounts.isEmpty {
            do {
                try keychain.deleteAll()
            } catch {
                return
            }
        }
        defaults.set(true, forKey: orphanCleanupDoneKey)
    }

    /// Removes an account and its token. Throws — and keeps the account — if
    /// the token cannot be deleted from the keychain, so the UI never reports
    /// as removed a token that is still on the device (audit 2026-12, B-05).
    func removeAccount(_ account: StoredAccount) throws {
        try keychain.delete(account: account.tokenKeychainAccount)
        let remaining = accounts.filter { $0.id != account.id }
        try accountStore.saveAccounts(remaining)
        zoneCache.invalidate(accountID: account.id)
        zoneLists[account.id] = nil
        accounts = remaining
        let removedID = account.id
        Task { await tokenCache.invalidate(accountID: removedID) }
        if activeAccount?.id == account.id {
            if let next = remaining.first {
                switchToAccount(next)
            } else {
                activeAccount = nil
                accountStore.setActiveAccountID(nil)
                authStatus = .unauthenticated
            }
        }
    }

    /// Stores `token` as the new token of `account`, which keeps its ID,
    /// label, favorites and history. For a token Cloudflare no longer
    /// accepts (revoked, deleted, expired): the zone list offers it instead
    /// of adding a second account. `cloudflareAccountID` is the first account
    /// the new token reaches (kept when Cloudflare lists none).
    func replaceToken(of account: StoredAccount, with token: String, cloudflareAccountID: String?) async throws {
        guard let idx = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        try keychain.save(token: token, forAccount: account.tokenKeychainAccount)
        await tokenCache.set(accountID: account.id, token: token)
        tokenExpiry[account.id] = nil
        tokenExpiryChecked.remove(account.id)
        let original = accounts[idx]
        if let cloudflareAccountID, cloudflareAccountID != original.cloudflareAccountID {
            var updated = accounts
            updated[idx] = StoredAccount(
                id: original.id,
                cloudflareAccountID: cloudflareAccountID,
                label: original.label,
                tokenKeychainAccount: original.tokenKeychainAccount,
                addedAt: original.addedAt
            )
            try accountStore.saveAccounts(updated)
            accounts = updated
            if activeAccount?.id == account.id {
                activeAccount = updated[idx]
                authStatus = .authenticated(updated[idx])
            }
        }
    }

    func renameAccount(_ account: StoredAccount, to newLabel: String) {
        let trimmed = newLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var updated = accounts
        guard let idx = updated.firstIndex(where: { $0.id == account.id }) else { return }
        let original = updated[idx]
        updated[idx] = StoredAccount(
            id: original.id,
            cloudflareAccountID: original.cloudflareAccountID,
            label: trimmed,
            tokenKeychainAccount: original.tokenKeychainAccount,
            addedAt: original.addedAt
        )
        try? accountStore.saveAccounts(updated)
        accounts = updated
        if activeAccount?.id == account.id {
            activeAccount = updated[idx]
            authStatus = .authenticated(updated[idx])
        }
    }
}

/// A store whose tokens may still sit in the legacy macOS keychain.
protocol LegacyKeychainMigrating {
    func migrateLegacyItems() -> KeychainMigrator.Report
}

extension KeychainManager: LegacyKeychainMigrating {}

/// `UserDefaults` is thread-safe; this only carries it into a detached task.
private struct UncheckedDefaults: @unchecked Sendable {
    let defaults: UserDefaults
    init(_ defaults: UserDefaults) { self.defaults = defaults }
}
