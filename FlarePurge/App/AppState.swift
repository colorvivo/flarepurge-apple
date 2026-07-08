import Foundation
import Observation
import CloudflareKit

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

    let keychain: KeychainProviding
    let accountStore: AccountStoring
    let apiClient: APIClientProtocol
    let authService: AuthServicing
    let zoneService: ZoneServicing
    let cacheService: CacheServicing
    let favoritesRepository: FavoritesRepository
    let zoneCache: ZoneCaching
    private let tokenCache: TokenCache

    init(
        keychain: KeychainProviding? = nil,
        accountStore: AccountStoring? = nil,
        apiClient: APIClientProtocol? = nil,
        favoritesRepository: FavoritesRepository? = nil,
        zoneCache: ZoneCaching? = nil
    ) {
        let defaults = UserDefaults(suiteName: Constants.Storage.preferencesSuiteName) ?? .standard
        let resolvedKeychain = keychain ?? KeychainManager(options: .init(
            service: Constants.App.keychainService,
            accessGroup: Constants.App.keychainAccessGroup,
            synchronizable: false
        ))
        let resolvedStore = accountStore ?? UserDefaultsAccountStore(defaults: defaults)
        self.keychain = resolvedKeychain
        self.accountStore = resolvedStore

        // In-memory token cache keyed by StoredAccount.id. Keeps the keychain from
        // being queried on every HTTP request (which used to spam the macOS access
        // dialog). Invalidated by AppState when an account changes.
        let tokenCache = TokenCache()
        self.tokenCache = tokenCache
        let tokenProvider: @Sendable () async -> String? = { [resolvedKeychain, resolvedStore, tokenCache] in
            guard let activeID = resolvedStore.activeAccountID() else { return nil }
            if let cached = await tokenCache.get(accountID: activeID) {
                return cached
            }
            guard let accounts = try? resolvedStore.loadAccounts(),
                  let account = accounts.first(where: { $0.id == activeID }),
                  let token = try? resolvedKeychain.loadToken(forAccount: account.tokenKeychainAccount)
            else {
                return nil
            }
            await tokenCache.set(accountID: activeID, token: token)
            return token
        }

        let resolvedClient = apiClient ?? APIClient.makeDefault(tokenProvider: tokenProvider)
        self.apiClient = resolvedClient
        self.authService = AuthService(client: resolvedClient)
        // In demo mode swap the real Cloudflare ZoneService for a fixture
        // one so background refreshes return our demo zones instead of
        // hitting the network with a fake token.
        if DemoMode.isEnabled {
            self.zoneService = DemoZoneService()
        } else {
            self.zoneService = ZoneService(client: resolvedClient)
        }
        self.cacheService = CacheService(client: resolvedClient)
        self.favoritesRepository = favoritesRepository ?? Self.defaultFavoritesRepository(defaults: defaults)
        // In demo mode prefer the in-memory cache — the simulator typically
        // has no App Group entitlement, so FileZoneCache is a no-op there.
        if DemoMode.isEnabled {
            self.zoneCache = zoneCache ?? InMemoryZoneCache()
        } else {
            self.zoneCache = zoneCache ?? FileZoneCache()
        }

        loadExistingSession()
    }

    private static func defaultFavoritesRepository(defaults: UserDefaults) -> FavoritesRepository {
        #if canImport(CloudKit) && !DEBUG
        // Release builds ship with the full entitlement set (iCloud Services +
        // ubiquity container), so CloudKit sync is safe to activate. Debug,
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
        if DemoMode.isEnabled {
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
        try? zoneCache.save(accountID: demo.id, zones: DemoMode.zones)
        // Seed favorites directly in UserDefaults (same key the repository uses)
        // so currentIDs() returns them without having to call async setFavorite.
        let defaults = UserDefaults(suiteName: Constants.Storage.preferencesSuiteName) ?? .standard
        defaults.set(DemoMode.favoriteIDs, forKey: "flarepurge.favoriteZoneIDs.v1")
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

    func switchToAccount(_ account: StoredAccount) {
        guard accounts.contains(where: { $0.id == account.id }) else { return }
        activeAccount = account
        accountStore.setActiveAccountID(account.id)
        authStatus = .authenticated(account)
    }

    func signOutAll() {
        for account in accounts {
            try? keychain.delete(account: account.tokenKeychainAccount)
            zoneCache.invalidate(accountID: account.id)
        }
        try? accountStore.saveAccounts([])
        accountStore.setActiveAccountID(nil)
        accounts = []
        activeAccount = nil
        authStatus = .unauthenticated
        Task { await tokenCache.invalidateAll() }
    }

    func removeAccount(_ account: StoredAccount) {
        try? keychain.delete(account: account.tokenKeychainAccount)
        zoneCache.invalidate(accountID: account.id)
        let remaining = accounts.filter { $0.id != account.id }
        try? accountStore.saveAccounts(remaining)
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
