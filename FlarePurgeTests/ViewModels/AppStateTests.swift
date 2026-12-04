import XCTest
@testable import FlarePurge
import CloudflareKit
import Security

@MainActor
final class AppStateTests: XCTestCase {
    private func makeState() -> AppState {
        AppState(
            keychain: EphemeralKeychain(),
            accountStore: InMemoryAccountStore()
        )
    }

    private func makeAccount(id: String = UUID().uuidString, label: String = "Primary") -> StoredAccount {
        StoredAccount(
            id: id,
            cloudflareAccountID: "cf_\(id.prefix(4))",
            label: label,
            tokenKeychainAccount: "cfToken-\(id)"
        )
    }

    func test_addAccount_setsActive() throws {
        let state = makeState()
        let account = makeAccount()
        try state.addAccount(account)
        XCTAssertEqual(state.activeAccount?.id, account.id)
        XCTAssertEqual(state.accounts.count, 1)
    }

    /// QA 1.8: a token Cloudflare rejects is replaced in place, so the
    /// account keeps its ID (favorites, history) and label.
    func test_replaceToken_keepsAccountAndStoresTheNewToken() async throws {
        let keychain = EphemeralKeychain()
        let state = AppState(keychain: keychain, accountStore: InMemoryAccountStore())
        let account = makeAccount(label: "Acme")
        try keychain.save(token: "old_token", forAccount: account.tokenKeychainAccount)
        try state.addAccount(account)

        try await state.replaceToken(of: account, with: "new_token", cloudflareAccountID: "cf_new")

        XCTAssertEqual(try keychain.loadToken(forAccount: account.tokenKeychainAccount), "new_token")
        XCTAssertEqual(state.accounts.count, 1)
        XCTAssertEqual(state.accounts.first?.id, account.id)
        XCTAssertEqual(state.accounts.first?.label, "Acme")
        XCTAssertEqual(state.accounts.first?.cloudflareAccountID, "cf_new")
        XCTAssertEqual(state.activeAccount?.cloudflareAccountID, "cf_new")
        XCTAssertEqual(state.account(withToken: "new_token")?.id, account.id)
        XCTAssertNil(state.account(withToken: "old_token"))
    }

    func test_replaceToken_keepsTheCloudflareAccountWhenNoneIsListed() async throws {
        let state = makeState()
        let account = makeAccount()
        try state.addAccount(account)
        try await state.replaceToken(of: account, with: "new_token", cloudflareAccountID: nil)
        XCTAssertEqual(state.accounts.first?.cloudflareAccountID, account.cloudflareAccountID)
    }

    func test_rejectedTokenErrorsOfferANewToken() {
        XCTAssertTrue(ZoneListViewModel.isRejectedToken(CloudflareAPIError.unauthorized(.invalid)))
        XCTAssertTrue(ZoneListViewModel.isRejectedToken(CloudflareAPIError.unauthorized(.expired)))
        XCTAssertFalse(ZoneListViewModel.isRejectedToken(CloudflareAPIError.forbidden(missingScope: nil)))
        XCTAssertFalse(ZoneListViewModel.isRejectedToken(CloudflareAPIError.networkUnavailable))
    }

    func test_switchToAccount_changesActive() throws {
        let state = makeState()
        let a = makeAccount(label: "A")
        let b = makeAccount(label: "B")
        try state.addAccount(a)
        try state.addAccount(b)
        state.switchToAccount(a)
        XCTAssertEqual(state.activeAccount?.id, a.id)
        state.switchToAccount(b)
        XCTAssertEqual(state.activeAccount?.id, b.id)
    }

    func test_switchToAccount_ignoresUnknown() throws {
        let state = makeState()
        let a = makeAccount(label: "A")
        try state.addAccount(a)
        let ghost = makeAccount(label: "ghost")
        state.switchToAccount(ghost)
        XCTAssertEqual(state.activeAccount?.id, a.id, "Unknown accounts must not become active")
    }

    func test_removeActiveAccount_promotesAnother() throws {
        let state = makeState()
        let a = makeAccount(label: "A")
        let b = makeAccount(label: "B")
        try state.addAccount(a)
        try state.addAccount(b)
        state.switchToAccount(a)
        try state.removeAccount(a)
        XCTAssertEqual(state.accounts.count, 1)
        XCTAssertEqual(state.activeAccount?.id, b.id, "Removing the active account should promote the remaining one")
    }

    func test_removeLastAccount_clearsActiveAndLogsOut() throws {
        let state = makeState()
        let a = makeAccount()
        try state.addAccount(a)
        try state.removeAccount(a)
        XCTAssertNil(state.activeAccount)
        XCTAssertEqual(state.authStatus, .unauthenticated)
        XCTAssertTrue(state.accounts.isEmpty)
    }

    func test_renameAccount_updatesLabelAndActive() throws {
        let state = makeState()
        let a = makeAccount(label: "Old")
        try state.addAccount(a)
        state.renameAccount(a, to: "New")
        XCTAssertEqual(state.activeAccount?.label, "New")
        XCTAssertEqual(state.accounts.first?.label, "New")
    }

    func test_renameAccount_ignoresEmptyLabel() throws {
        let state = makeState()
        let a = makeAccount(label: "Keep")
        try state.addAccount(a)
        state.renameAccount(a, to: "   ")
        XCTAssertEqual(state.activeAccount?.label, "Keep", "Whitespace-only labels must be rejected")
    }

    func test_removeAccount_keepsAccountWhenKeychainDeleteFails() throws {
        let keychain = FailingDeleteKeychain()
        let state = AppState(keychain: keychain, accountStore: InMemoryAccountStore())
        let a = makeAccount(label: "A")
        try state.addAccount(a)
        try keychain.save(token: "secret", forAccount: a.tokenKeychainAccount)

        XCTAssertThrowsError(try state.removeAccount(a))
        XCTAssertEqual(state.accounts.map(\.id), [a.id], "Account must stay listed while its token is still stored")
        XCTAssertEqual(state.activeAccount?.id, a.id)
        XCTAssertFalse(state.removeAccountReportingFailure(a))
    }

    func test_removeAccount_deletesToken() throws {
        let keychain = EphemeralKeychain()
        let state = AppState(keychain: keychain, accountStore: InMemoryAccountStore())
        let a = makeAccount()
        try state.addAccount(a)
        try keychain.save(token: "secret", forAccount: a.tokenKeychainAccount)
        try state.removeAccount(a)
        XCTAssertNil(try keychain.loadToken(forAccount: a.tokenKeychainAccount))
    }

    // MARK: - Demo mode isolation (R-0)

    func test_demoMode_usesInMemoryKeychainAndAccountStore() {
        let state = AppState(demoMode: true)
        XCTAssertTrue(state.keychain is EphemeralKeychain, "Demo runs must never open the real keychain")
        XCTAssertTrue(state.accountStore is VolatileAccountStore, "Demo runs must never write the real account list")
        XCTAssertEqual(state.activeAccount?.id, DemoMode.accountID)
        XCTAssertEqual(state.accountStore.activeAccountID(), DemoMode.accountID)
    }

    func test_demoMode_doesNotOverwriteRealFavorites() {
        let real = UserDefaults(suiteName: Constants.Storage.preferencesSuiteName) ?? .standard
        let key = FavoritesRepository.storageKey
        let saved = real.object(forKey: key)
        defer { real.set(saved, forKey: key) }
        real.set(["real_zone"], forKey: key)

        let state = AppState(demoMode: true)

        XCTAssertEqual(real.stringArray(forKey: key), ["real_zone"], "Demo favorites leaked into the real suite")
        XCTAssertEqual(state.favoritesRepository.currentIDs(), Set(DemoMode.favoriteIDs))
    }

    func test_demoMode_neverBuildsOrMigratesTheRealKeychain() {
        let setup = AppState.resolveKeychain(injected: nil, demoMode: true, makeReal: {
            XCTFail("Demo mode must not build the real keychain")
            return SpyKeychain()
        })
        XCTAssertTrue(setup.keychain is EphemeralKeychain)
        XCTAssertFalse(setup.isReal)
        XCTAssertNil(setup.legacyMigration)
    }

    func test_demoMode_appStateStartsNoMigration() {
        let state = AppState(demoMode: true)
        XCTAssertNil(state.legacyKeychainMigration)
    }

    func test_injectedKeychain_isUsedAsIs_andNotMigrated() {
        let injected = EphemeralKeychain()
        let setup = AppState.resolveKeychain(injected: injected, demoMode: false, makeReal: {
            XCTFail("An injected keychain must not build the real one")
            return SpyKeychain()
        })
        XCTAssertTrue(setup.keychain as AnyObject === injected)
        XCTAssertFalse(setup.isReal)
        XCTAssertNil(setup.legacyMigration)
        XCTAssertNil(AppState(keychain: injected, accountStore: InMemoryAccountStore()).legacyKeychainMigration)
    }

    func test_realKeychain_offersTheLegacyMigrationOnMac() throws {
        let spy = SpyKeychain()
        let setup = AppState.resolveKeychain(injected: nil, demoMode: false, makeReal: { spy })
        XCTAssertTrue(setup.isReal)
        XCTAssertTrue(setup.keychain is SpyKeychain)
        let migrate = try XCTUnwrap(setup.legacyMigration)
        XCTAssertEqual(spy.migrations, 0, "Resolving must not migrate on the spot")
        _ = migrate()
        XCTAssertEqual(spy.migrations, 1)
    }

    // MARK: - Legacy keychain migration (M-02, R-0, P-5)

    func test_legacyMigration_runsOffTheMainThread_andOnlyOnce() async throws {
        let defaults = makeDefaults()
        let probe = MigrationProbe(report: KeychainMigrator.Report(migrated: 2))

        let task = try XCTUnwrap(AppState.startLegacyKeychainMigration(defaults: defaults, migrate: probe.run))
        await task.value

        XCTAssertEqual(probe.calls, 1)
        XCTAssertEqual(probe.ranOnMainThread, false, "The migration must not block the main thread")
        XCTAssertTrue(defaults.bool(forKey: AppState.legacyKeychainMigrationDoneKey))
        XCTAssertNil(AppState.startLegacyKeychainMigration(defaults: defaults, migrate: probe.run),
                     "Once it succeeded it never runs again")
        XCTAssertEqual(probe.calls, 1)
    }

    func test_legacyMigration_withNothingToMove_isMarkedDone() async throws {
        let defaults = makeDefaults()
        let probe = MigrationProbe(report: KeychainMigrator.Report())
        let task = try XCTUnwrap(AppState.startLegacyKeychainMigration(defaults: defaults, migrate: probe.run))
        await task.value
        XCTAssertTrue(defaults.bool(forKey: AppState.legacyKeychainMigrationDoneKey))
    }

    func test_legacyMigration_afterAFailure_runsAgainNextLaunch() async throws {
        let defaults = makeDefaults()
        let failing = MigrationProbe(report: KeychainMigrator.Report(migrated: 1, failed: 1))
        let first = try XCTUnwrap(AppState.startLegacyKeychainMigration(defaults: defaults, migrate: failing.run))
        await first.value
        XCTAssertFalse(defaults.bool(forKey: AppState.legacyKeychainMigrationDoneKey))

        let next = AppState.startLegacyKeychainMigration(defaults: defaults, migrate: failing.run)
        XCTAssertNotNil(next, "A token left behind must be retried")
        await next?.value
        XCTAssertEqual(failing.calls, 2)
    }

    // MARK: - VolatileUserDefaults (test and demo defaults)

    func test_volatileDefaults_typedAccessorsRoundTrip_andNothingReachesTheAppDomain() {
        let defaults = VolatileUserDefaults()
        let key = "VolatileUserDefaultsProbe"
        defaults.set(["a", "b"], forKey: key)
        defaults.set(true, forKey: key + ".bool")
        defaults.set(["z": true], forKey: key + ".dict")
        defaults.set("s", forKey: key + ".string")
        XCTAssertEqual(defaults.stringArray(forKey: key), ["a", "b"])
        XCTAssertTrue(defaults.bool(forKey: key + ".bool"))
        XCTAssertEqual(defaults.dictionary(forKey: key + ".dict") as? [String: Bool], ["z": true])
        XCTAssertEqual(defaults.string(forKey: key + ".string"), "s")
        defaults.removeObject(forKey: key)
        XCTAssertNil(defaults.stringArray(forKey: key))
        XCTAssertNil(UserDefaults.standard.object(forKey: key + ".bool"), "Writes must stay in memory")
        XCTAssertNil(VolatileUserDefaults().object(forKey: key + ".string"), "Instances share nothing")
    }

    // MARK: - First-launch orphan cleanup (B-05)

    /// In memory: a named suite leaves an empty plist in ~/Library/Preferences
    /// even after `removePersistentDomain(forName:)`.
    private func makeDefaults() -> UserDefaults {
        VolatileUserDefaults()
    }

    func test_firstLaunch_withoutAccounts_wipesOrphanedTokens() throws {
        let defaults = makeDefaults()
        let keychain = EphemeralKeychain()
        try keychain.save(token: "orphan", forAccount: "cfToken-old")

        AppState.cleanUpOrphanedTokensOnFirstLaunch(defaults: defaults, accountStore: InMemoryAccountStore(), keychain: keychain)

        XCTAssertTrue(try keychain.listAccounts().isEmpty)
        XCTAssertTrue(defaults.bool(forKey: AppState.orphanCleanupDoneKey))
    }

    func test_firstLaunch_withAccounts_keepsTokens() throws {
        let defaults = makeDefaults()
        let keychain = EphemeralKeychain()
        let store = InMemoryAccountStore()
        let a = makeAccount()
        try store.saveAccounts([a])
        try keychain.save(token: "live", forAccount: a.tokenKeychainAccount)

        AppState.cleanUpOrphanedTokensOnFirstLaunch(defaults: defaults, accountStore: store, keychain: keychain)

        XCTAssertEqual(try keychain.loadToken(forAccount: a.tokenKeychainAccount), "live")
        XCTAssertTrue(defaults.bool(forKey: AppState.orphanCleanupDoneKey))
    }

    func test_cleanupRunsOnlyOnce() throws {
        let defaults = makeDefaults()
        defaults.set(true, forKey: AppState.orphanCleanupDoneKey)
        let keychain = EphemeralKeychain()
        try keychain.save(token: "t", forAccount: "cfToken-x")

        AppState.cleanUpOrphanedTokensOnFirstLaunch(defaults: defaults, accountStore: InMemoryAccountStore(), keychain: keychain)

        XCTAssertEqual(try keychain.listAccounts(), ["cfToken-x"])
    }
}

private final class FailingDeleteKeychain: KeychainProviding, @unchecked Sendable {
    private let inner = EphemeralKeychain()
    func save(token: String, forAccount account: String) throws { try inner.save(token: token, forAccount: account) }
    func loadToken(forAccount account: String) throws -> String? { try inner.loadToken(forAccount: account) }
    func delete(account: String) throws { throw KeychainError.unhandled(errSecInteractionNotAllowed) }
    func deleteAll() throws { throw KeychainError.unhandled(errSecInteractionNotAllowed) }
    func listAccounts() throws -> [String] { try inner.listAccounts() }
}

/// A keychain that counts legacy migrations.
private final class SpyKeychain: KeychainProviding, LegacyKeychainMigrating, @unchecked Sendable {
    private let inner = EphemeralKeychain()
    private(set) var migrations = 0
    func save(token: String, forAccount account: String) throws { try inner.save(token: token, forAccount: account) }
    func loadToken(forAccount account: String) throws -> String? { try inner.loadToken(forAccount: account) }
    func delete(account: String) throws { try inner.delete(account: account) }
    func deleteAll() throws { try inner.deleteAll() }
    func listAccounts() throws -> [String] { try inner.listAccounts() }
    func migrateLegacyItems() -> KeychainMigrator.Report {
        migrations += 1
        return KeychainMigrator.Report()
    }
}

/// Records how the migration closure was called.
private final class MigrationProbe: @unchecked Sendable {
    private let lock = NSLock()
    private let report: KeychainMigrator.Report
    private var callCount = 0
    private var mainThread: Bool?

    init(report: KeychainMigrator.Report) { self.report = report }

    var calls: Int { lock.lock(); defer { lock.unlock() }; return callCount }
    var ranOnMainThread: Bool? { lock.lock(); defer { lock.unlock() }; return mainThread }

    var run: @Sendable () -> KeychainMigrator.Report {
        { [self] in
            lock.lock(); defer { lock.unlock() }
            callCount += 1
            mainThread = Thread.isMainThread
            return report
        }
    }
}
