import XCTest
@testable import FlarePurge

final class FavoritesRepositoryTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let suiteName = "FavoritesRepositoryTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    func test_setFavorite_true_writesLocalAndRemote() async {
        let defaults = makeDefaults()
        let cloud = MockCloudKitDatabase()
        let repo = FavoritesRepository(local: defaults, cloud: cloud)

        await repo.setFavorite(zoneID: "zone_1", isFavorite: true)

        XCTAssertEqual(repo.currentIDs(), ["zone_1"])
        let addCalls = await cloud.addCalls
        XCTAssertEqual(addCalls, ["zone_1"])
    }

    func test_setFavorite_false_removesLocalAndRemote() async {
        let defaults = makeDefaults()
        defaults.set(["zone_1", "zone_2"], forKey: "flarepurge.favoriteZoneIDs.v1")
        let cloud = MockCloudKitDatabase(initial: ["zone_1", "zone_2"])
        let repo = FavoritesRepository(local: defaults, cloud: cloud)

        await repo.setFavorite(zoneID: "zone_1", isFavorite: false)

        XCTAssertEqual(repo.currentIDs(), ["zone_2"])
        let removeCalls = await cloud.removeCalls
        XCTAssertEqual(removeCalls, ["zone_1"])
    }

    func test_setFavorite_cloudFailure_localStateStillUpdated() async {
        let defaults = makeDefaults()
        let cloud = MockCloudKitDatabase()
        await setAddError(on: cloud, to: TestError.simulated)
        let repo = FavoritesRepository(local: defaults, cloud: cloud)

        await repo.setFavorite(zoneID: "zone_1", isFavorite: true)

        // Local write happens BEFORE the cloud call, so a cloud error must
        // not roll back the local state.
        XCTAssertEqual(repo.currentIDs(), ["zone_1"])
    }

    func test_reconcile_unionsRemoteAndLocal() async {
        let defaults = makeDefaults()
        defaults.set(["local_only", "shared"], forKey: "flarepurge.favoriteZoneIDs.v1")
        let cloud = MockCloudKitDatabase(initial: ["remote_only", "shared"])
        let repo = FavoritesRepository(local: defaults, cloud: cloud)

        await repo.reconcile()

        XCTAssertEqual(repo.currentIDs(), ["local_only", "shared", "remote_only"])
    }

    func test_reconcile_cloudFailure_preservesLocal() async {
        let defaults = makeDefaults()
        defaults.set(["local_a", "local_b"], forKey: "flarepurge.favoriteZoneIDs.v1")
        let cloud = MockCloudKitDatabase()
        await setFetchError(on: cloud, to: TestError.simulated)
        let repo = FavoritesRepository(local: defaults, cloud: cloud)

        await repo.reconcile()

        XCTAssertEqual(repo.currentIDs(), ["local_a", "local_b"])
    }

    func test_noCloud_operatesLocalOnly() async {
        let defaults = makeDefaults()
        let repo = FavoritesRepository(local: defaults, cloud: nil)

        await repo.setFavorite(zoneID: "zone_1", isFavorite: true)
        await repo.reconcile()

        XCTAssertEqual(repo.currentIDs(), ["zone_1"])
    }

    // MARK: - Helpers

    private func setAddError(on cloud: MockCloudKitDatabase, to error: Error) async {
        await cloud.setAddError(error)
    }

    private func setFetchError(on cloud: MockCloudKitDatabase, to error: Error) async {
        await cloud.setFetchError(error)
    }
}

private enum TestError: Error {
    case simulated
}

private extension MockCloudKitDatabase {
    func setAddError(_ error: Error?) { addError = error }
    func setFetchError(_ error: Error?) { fetchError = error }
    func setRemoveError(_ error: Error?) { removeError = error }
}
