import XCTest
import CloudflareKit
@testable import FlarePurge

@MainActor
final class FavoritesRepositoryTests: XCTestCase {
    /// In memory: a named suite leaves an empty plist in ~/Library/Preferences
    /// even after `removePersistentDomain(forName:)`.
    private func makeDefaults() -> UserDefaults {
        VolatileUserDefaults()
    }

    /// Repository already synced once with `cloud`, so it has a baseline.
    private func makeSyncedRepo(
        local: [String],
        cloud: MockCloudKitDatabase,
        defaults: UserDefaults? = nil
    ) async -> FavoritesRepository {
        let defaults = defaults ?? makeDefaults()
        defaults.set(local, forKey: FavoritesRepository.storageKey)
        let repo = FavoritesRepository(local: defaults, cloud: cloud)
        await repo.sync()
        return repo
    }

    // MARK: - Basics

    func test_setFavorite_true_writesLocalAndRemote() async {
        let cloud = MockCloudKitDatabase()
        let repo = FavoritesRepository(local: makeDefaults(), cloud: cloud)

        repo.setFavorite(zoneID: "zone_1", isFavorite: true)
        XCTAssertEqual(repo.currentIDs(), ["zone_1"], "Local state must change synchronously")
        await repo.waitForPendingOperations()

        let remote = await cloud.ids
        XCTAssertEqual(remote, ["zone_1"])
        XCTAssertTrue(repo.pending.isEmpty)
    }

    func test_setFavorite_false_removesLocalAndRemote() async {
        let cloud = MockCloudKitDatabase(initial: ["zone_1", "zone_2"])
        let repo = await makeSyncedRepo(local: ["zone_1", "zone_2"], cloud: cloud)

        repo.setFavorite(zoneID: "zone_1", isFavorite: false)
        await repo.waitForPendingOperations()

        XCTAssertEqual(repo.currentIDs(), ["zone_2"])
        let remote = await cloud.ids
        XCTAssertEqual(remote, ["zone_2"])
    }

    func test_noCloud_operatesLocalOnly() async {
        let repo = FavoritesRepository(local: makeDefaults(), cloud: nil)

        repo.setFavorite(zoneID: "zone_1", isFavorite: true)
        await repo.sync()

        XCTAssertEqual(repo.currentIDs(), ["zone_1"])
        XCTAssertTrue(repo.pending.isEmpty, "Without CloudKit nothing should be queued")
    }

    func test_stateSurvivesRelaunch() async {
        let defaults = makeDefaults()
        let repo = FavoritesRepository(local: defaults, cloud: nil)
        repo.setFavorite(zoneID: "b", isFavorite: true)
        repo.setFavorite(zoneID: "a", isFavorite: true)

        let relaunched = FavoritesRepository(local: defaults, cloud: nil)
        XCTAssertEqual(relaunched.orderedIDs, ["b", "a"])
    }

    // MARK: - Root cause 1: union merge resurrected and never propagated removals

    func test_removalOnAnotherDevice_propagates() async {
        let cloud = MockCloudKitDatabase(initial: ["a", "b"])
        let repo = await makeSyncedRepo(local: ["a", "b"], cloud: cloud)

        // Another device unstars "a".
        try? await cloud.removeFavorite(zoneID: "a")
        await repo.sync()

        XCTAssertEqual(repo.currentIDs(), ["b"], "Before 1.7.4 the union kept \"a\" forever")
    }

    func test_offlineRemoval_isNotResurrectedAndIsRetried() async {
        let cloud = MockCloudKitDatabase(initial: ["a", "b"])
        let defaults = makeDefaults()
        let repo = await makeSyncedRepo(local: ["a", "b"], cloud: cloud, defaults: defaults)

        await cloud.setRemoveError(TestError.offline)
        repo.setFavorite(zoneID: "a", isFavorite: false)
        await repo.waitForPendingOperations()
        XCTAssertEqual(repo.pending, ["a": false], "A failed delete must stay queued")

        // The remote still has "a": a sync must not bring it back.
        await repo.sync()
        XCTAssertEqual(repo.currentIDs(), ["b"], "Before 1.7.4 the union resurrected \"a\"")

        // Relaunch while still queued, then the network comes back.
        let relaunched = FavoritesRepository(local: defaults, cloud: cloud)
        XCTAssertEqual(relaunched.pending, ["a": false], "The outbox must survive a relaunch")
        await cloud.setRemoveError(nil)
        await relaunched.sync()

        XCTAssertEqual(relaunched.currentIDs(), ["b"])
        let remote = await cloud.ids
        XCTAssertEqual(remote, ["b"])
        XCTAssertTrue(relaunched.pending.isEmpty)
    }

    func test_offlineAdd_isRetriedOnNextSync() async {
        let cloud = MockCloudKitDatabase()
        let repo = FavoritesRepository(local: makeDefaults(), cloud: cloud)
        await cloud.setAddError(TestError.offline)

        repo.setFavorite(zoneID: "a", isFavorite: true)
        await repo.waitForPendingOperations()
        var remote = await cloud.ids
        XCTAssertTrue(remote.isEmpty)

        await cloud.setAddError(nil)
        await repo.sync()
        remote = await cloud.ids
        XCTAssertEqual(remote, ["a"], "Before 1.7.4 a failed add was never retried")
    }

    // MARK: - Root cause 2: concurrent toggles raced each other

    func test_rapidToggles_endInTheLastState_locallyAndRemotely() async {
        let cloud = MockCloudKitDatabase()
        let repo = FavoritesRepository(local: makeDefaults(), cloud: cloud)
        await cloud.pause()

        repo.toggle(zoneID: "a")   // on
        repo.toggle(zoneID: "a")   // off
        repo.toggle(zoneID: "a")   // on
        repo.toggle(zoneID: "a")   // off
        repo.toggle(zoneID: "b")   // on
        XCTAssertEqual(repo.currentIDs(), ["b"])

        await cloud.resume()
        await repo.waitForPendingOperations()

        let remote = await cloud.ids
        XCTAssertEqual(remote, ["b"])
        XCTAssertEqual(repo.currentIDs(), ["b"])
        XCTAssertTrue(repo.pending.isEmpty)
    }

    func test_toggleWhilePushInFlight_winsOverTheInFlightPush() async {
        let cloud = MockCloudKitDatabase()
        let repo = FavoritesRepository(local: makeDefaults(), cloud: cloud)
        await cloud.pause()

        repo.setFavorite(zoneID: "a", isFavorite: true)
        // Let the push start and block inside the mock.
        await Task.yield(); await Task.yield()
        repo.setFavorite(zoneID: "a", isFavorite: false)
        await cloud.resume()
        await repo.waitForPendingOperations()

        let remote = await cloud.ids
        XCTAssertEqual(remote, [], "The later local change must reach CloudKit last")
        XCTAssertFalse(repo.isFavorite("a"))
    }

    func test_toggleDuringSync_isNotOverwrittenByTheFetch() async {
        let cloud = MockCloudKitDatabase(initial: ["a"])
        let repo = await makeSyncedRepo(local: ["a"], cloud: cloud)

        let sync = Task { await repo.sync() }
        repo.setFavorite(zoneID: "a", isFavorite: false)   // while the sync is queued/running
        await sync.value
        await repo.waitForPendingOperations()

        XCTAssertFalse(repo.isFavorite("a"), "Before 1.7.4 the reconcile could put the star back")
        let remote = await cloud.ids
        XCTAssertEqual(remote, [])
    }

    // MARK: - Root cause 3: eventual consistency of the CloudKit query

    func test_queryLag_doesNotDeleteAJustSavedFavorite() async {
        let cloud = MockCloudKitDatabase(initial: ["a"])
        let repo = await makeSyncedRepo(local: ["a"], cloud: cloud)
        repo.setFavorite(zoneID: "b", isFavorite: true)
        await repo.waitForPendingOperations()

        await cloud.setQueryOverride(["a"])   // index hasn't caught up with "b"
        await repo.sync()

        XCTAssertEqual(repo.currentIDs(), ["a", "b"])
    }

    func test_queryLag_doesNotResurrectAJustDeletedFavorite() async {
        let cloud = MockCloudKitDatabase(initial: ["a", "b"])
        let repo = await makeSyncedRepo(local: ["a", "b"], cloud: cloud)
        repo.setFavorite(zoneID: "b", isFavorite: false)
        await repo.waitForPendingOperations()

        await cloud.setQueryOverride(["a", "b"])   // index still lists "b"
        await repo.sync()

        XCTAssertEqual(repo.currentIDs(), ["a"])
        let remote = await cloud.ids
        XCTAssertEqual(remote, ["a"])
    }

    // MARK: - First sync, iCloud account and errors

    func test_firstSync_isUnion_andUploadsLocalOnlyFavorites() async {
        let defaults = makeDefaults()
        defaults.set(["local_only", "shared"], forKey: FavoritesRepository.storageKey)
        let cloud = MockCloudKitDatabase(initial: ["remote_only", "shared"])
        let repo = FavoritesRepository(local: defaults, cloud: cloud)

        await repo.sync()

        XCTAssertEqual(repo.currentIDs(), ["local_only", "shared", "remote_only"])
        let remote = await cloud.ids
        XCTAssertEqual(remote, ["local_only", "shared", "remote_only"])
    }

    func test_iCloudAccountChange_neverDeletesLocalFavorites() async {
        let cloud = MockCloudKitDatabase(initial: ["a"])
        let repo = await makeSyncedRepo(local: ["a"], cloud: cloud)

        // Another iCloud user with an empty database.
        await cloud.setAccount("icloud-user-B")
        await cloud.seedFavorites([])
        await repo.sync()

        XCTAssertEqual(repo.currentIDs(), ["a"], "A different iCloud user must not read as \"deleted everywhere\"")
        let remote = await cloud.ids
        XCTAssertEqual(remote, ["a"])
    }

    func test_noICloudAccount_keepsLocalStateAndQueue() async {
        let cloud = MockCloudKitDatabase(initial: ["remote"])
        await cloud.setAccountError(TestError.noAccount)
        await cloud.setAddError(TestError.noAccount)
        let repo = FavoritesRepository(local: makeDefaults(), cloud: cloud)

        repo.setFavorite(zoneID: "a", isFavorite: true)
        await repo.sync()

        XCTAssertEqual(repo.currentIDs(), ["a"])
        XCTAssertEqual(repo.pending, ["a": true])
        let fetches = await cloud.fetchCalls
        XCTAssertEqual(fetches, 0, "No fetch without an iCloud account")
    }

    func test_fetchFailure_preservesLocal() async {
        let defaults = makeDefaults()
        defaults.set(["local_a", "local_b"], forKey: FavoritesRepository.storageKey)
        let cloud = MockCloudKitDatabase()
        await cloud.setFetchError(TestError.offline)
        let repo = FavoritesRepository(local: defaults, cloud: cloud)

        await repo.sync()

        XCTAssertEqual(repo.currentIDs(), ["local_a", "local_b"])
    }

    func test_concurrentSyncs_shareOneFetch() async {
        let cloud = MockCloudKitDatabase(initial: ["a"])
        let repo = FavoritesRepository(local: makeDefaults(), cloud: cloud)

        async let first: Void = repo.sync()
        async let second: Void = repo.sync()
        async let third: Void = repo.sync()
        _ = await (first, second, third)

        let fetches = await cloud.fetchCalls
        XCTAssertLessThanOrEqual(fetches, 2, "Syncs waiting in the pipeline must be coalesced")
        XCTAssertEqual(repo.currentIDs(), ["a"])
    }

    // MARK: - Order

    func test_newFavoritesAreAppended() {
        let repo = FavoritesRepository(local: makeDefaults(), cloud: nil)
        repo.setFavorite(zoneID: "c", isFavorite: true)
        repo.setFavorite(zoneID: "a", isFavorite: true)
        repo.setFavorite(zoneID: "b", isFavorite: true)
        XCTAssertEqual(repo.orderedIDs, ["c", "a", "b"])
        XCTAssertEqual(repo.orderIndex(of: "a"), 1)
        XCTAssertNil(repo.orderIndex(of: "zzz"))
    }

    func test_remoteFavoritesAreAppendedByPinnedAt() async {
        let cloud = MockCloudKitDatabase()
        await cloud.seed([
            "late": Date(timeIntervalSince1970: 300),
            "early": Date(timeIntervalSince1970: 100),
            "middle": Date(timeIntervalSince1970: 200),
        ])
        let repo = await makeSyncedRepo(local: ["mine"], cloud: cloud)
        XCTAssertEqual(repo.orderedIDs, ["mine", "early", "middle", "late"])
    }

    func test_move_reordersAmongVisibleFavorites() {
        let repo = FavoritesRepository(local: makeDefaults(), cloud: nil)
        for id in ["a", "hidden", "b", "c"] { repo.setFavorite(zoneID: id, isFavorite: true) }

        // "hidden" belongs to another account and isn't on screen.
        XCTAssertTrue(repo.move(zoneID: "c", by: -1, among: ["a", "b", "c"]))
        XCTAssertEqual(repo.orderedIDs, ["a", "hidden", "c", "b"])
        XCTAssertTrue(repo.move(zoneID: "c", by: -1, among: ["a", "c", "b"]))
        XCTAssertEqual(repo.orderedIDs, ["c", "hidden", "a", "b"])
        XCTAssertFalse(repo.move(zoneID: "c", by: -1, among: ["c", "a", "b"]), "Already first")
        XCTAssertFalse(repo.move(zoneID: "x", by: 1, among: ["c", "a", "b"]), "Not a favorite")
    }

    func test_legacyUnorderedFavorites_areSortedByNameOnce() {
        let defaults = makeDefaults()
        defaults.set(["id_z", "id_unknown", "id_a"], forKey: FavoritesRepository.storageKey)
        let repo = FavoritesRepository(local: defaults, cloud: nil)

        repo.adoptInitialOrderIfNeeded(names: ["id_z": "zeta.com", "id_a": "alpha.com"])
        XCTAssertEqual(repo.orderedIDs, ["id_a", "id_z", "id_unknown"])

        repo.move(zoneID: "id_z", by: -1, among: ["id_a", "id_z"])
        repo.adoptInitialOrderIfNeeded(names: ["id_z": "zeta.com", "id_a": "alpha.com"])
        XCTAssertEqual(repo.orderedIDs, ["id_z", "id_a", "id_unknown"], "Runs only once")
    }

    func test_freshInstall_keepsTheOrderOfAdds() {
        let repo = FavoritesRepository(local: makeDefaults(), cloud: nil)
        repo.setFavorite(zoneID: "id_z", isFavorite: true)
        repo.setFavorite(zoneID: "id_a", isFavorite: true)
        repo.adoptInitialOrderIfNeeded(names: ["id_z": "zeta.com", "id_a": "alpha.com"])
        XCTAssertEqual(repo.orderedIDs, ["id_z", "id_a"])
    }

    // MARK: - Undo

    func test_undoRemoval_restoresThePosition_andRedoWorks() {
        let repo = FavoritesRepository(local: makeDefaults(), cloud: nil)
        for id in ["a", "b", "c"] { repo.setFavorite(zoneID: id, isFavorite: true) }
        let undo = UndoManager()
        undo.groupsByEvent = false

        undo.beginUndoGrouping()
        FavoriteActions.toggle(zoneID: "b", in: repo, undoManager: undo)
        undo.endUndoGrouping()
        XCTAssertEqual(repo.orderedIDs, ["a", "c"])

        undo.undo()
        XCTAssertEqual(repo.orderedIDs, ["a", "b", "c"])
        undo.redo()
        XCTAssertEqual(repo.orderedIDs, ["a", "c"])
    }
}

/// The view models of every screen read the same repository.
@MainActor
final class ZoneListFavoritesTests: XCTestCase {
    private func zone(_ id: String, _ name: String, account: String = "acc1") -> Zone {
        Zone(id: id, name: name, status: "active", nameServers: [], accountID: account, accountName: account)
    }

    private func makeState() -> AppState {
        let repo = FavoritesRepository(local: VolatileUserDefaults(), cloud: nil)
        return AppState(
            keychain: EphemeralKeychain(),
            accountStore: InMemoryAccountStore(),
            favoritesRepository: repo,
            zoneCache: InMemoryZoneCache()
        )
    }

    func test_toggleInOneScreen_showsInAnother() {
        let state = makeState()
        let list = ZoneListViewModel(appState: state)
        let table = ZoneListViewModel(appState: state)
        let example = zone("z1", "example.com")
        list.allZones = [example]
        table.allZones = [example]

        list.toggleFavorite(example)

        XCTAssertTrue(table.isFavorite(example), "Before 1.7.4 each view model kept its own copy")
        XCTAssertEqual(table.favorites.map(\.id), ["z1"])
        XCTAssertTrue(state.favoritesRepository.isFavorite("z1"), "The zone detail reads the repository")
    }

    func test_favoritesFollowTheUserOrder_andAllFavoritesIgnoresSearch() {
        let state = makeState()
        let vm = ZoneListViewModel(appState: state)
        vm.allZones = [zone("a", "alpha.com"), zone("b", "beta.com"), zone("c", "gamma.com")]
        vm.toggleFavorite(vm.allZones[2])
        vm.toggleFavorite(vm.allZones[0])

        XCTAssertEqual(vm.favorites.map(\.id), ["c", "a"])
        vm.moveFavorite(vm.allZones[0], by: -1)
        XCTAssertEqual(vm.favorites.map(\.id), ["a", "c"])
        XCTAssertFalse(vm.canMoveFavorite(vm.allZones[0], by: -1))
        XCTAssertTrue(vm.canMoveFavorite(vm.allZones[0], by: 1))

        vm.searchText = "gamma"
        vm.applySearchNow()
        XCTAssertEqual(vm.favorites.map(\.id), ["c"])
        XCTAssertEqual(vm.allFavorites.map(\.id), ["a", "c"], "\"Purge all favorites\" must not depend on the search")
    }

    /// Every "purge all favorites" entry point (Mac toolbar menu, iPhone flame
    /// menu, Mac compact floating button) opens the confirmation sheet with
    /// this target: every favorite, whatever the search shows.
    func test_allFavoritesPurgeTarget_coversEveryFavorite_evenWhileSearching() {
        let state = makeState()
        let vm = ZoneListViewModel(appState: state)
        vm.allZones = [zone("a", "alpha.com"), zone("b", "beta.com"), zone("c", "gamma.com")]
        vm.toggleFavorite(vm.allZones[0])
        vm.toggleFavorite(vm.allZones[2])
        vm.searchText = "gamma"
        vm.applySearchNow()

        let target = AccountPurgeTarget.allFavorites(vm.allFavorites)

        XCTAssertEqual(target.id, AccountPurgeTarget.favoritesID)
        XCTAssertEqual(target.zones.map(\.id), ["a", "c"])
        XCTAssertEqual(target.zones.count, vm.allFavorites.count,
                       "The sheet must purge as many zones as the button says")
    }

    func test_favoritesOfZonesNotVisibleToTheActiveToken_areHiddenButKept() {
        let state = makeState()
        state.favoritesRepository.setFavorite(zoneID: "other_account_zone", isFavorite: true)
        let vm = ZoneListViewModel(appState: state)
        vm.allZones = [zone("a", "alpha.com")]

        XCTAssertTrue(vm.allFavorites.isEmpty)
        XCTAssertTrue(state.favoritesRepository.isFavorite("other_account_zone"))
    }
}

private enum TestError: Error {
    case offline
    case noAccount
}
