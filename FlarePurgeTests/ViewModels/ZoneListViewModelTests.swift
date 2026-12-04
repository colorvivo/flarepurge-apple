import XCTest
@testable import FlarePurge
import CloudflareKit

@MainActor
final class ZoneListViewModelTests: XCTestCase {
    private func zone(_ id: String, _ name: String, account: String = "a1") -> Zone {
        Zone(id: id, name: name, status: "active", nameServers: [], accountID: account, accountName: account)
    }

    func test_appStateKeepsOneZoneListPerAccount() {
        let state = AppState(demoMode: true)
        let first = state.activeZoneList
        XCTAssertNotNil(first)
        XCTAssertTrue(first === state.activeZoneList, "Same model across tab and account switches")
        XCTAssertFalse(state.zoneList(forAccountID: "other") === first)
    }

    func test_loadIfNeeded_skipsFreshZones_andRevalidatesStaleOnes() async {
        let state = AppState(demoMode: true)
        guard let vm = state.activeZoneList else { return XCTFail("No zone list") }
        let now = Date()
        vm.allZones = [zone("only", "only.example")]
        vm.lastRefreshAt = now
        vm.isFromCache = false

        await vm.loadIfNeeded(now: now.addingTimeInterval(60))
        XCTAssertEqual(vm.allZones.map(\.id), ["only"], "Fresh zones are not fetched again")

        await vm.loadIfNeeded(now: now.addingTimeInterval(ZoneListViewModel.freshness + 1))
        XCTAssertEqual(vm.allZones.count, DemoMode.zones.count, "Stale zones are revalidated")
    }

    func test_searchIsDebounced_andClearingAppliesAtOnce() async throws {
        let state = AppState(demoMode: true)
        let vm = ZoneListViewModel(appState: state)
        vm.allZones = [zone("a", "alpha.com"), zone("b", "beta.com")]

        vm.searchText = "beta"
        XCTAssertEqual(vm.filteredZones.count, 2, "Not filtered while typing")
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(vm.filteredZones.map(\.id), ["b"])

        vm.searchText = ""
        XCTAssertEqual(vm.filteredZones.count, 2)
    }

    func test_derivedListsFollowZoneChanges() {
        let state = AppState(demoMode: true)
        let vm = ZoneListViewModel(appState: state)
        vm.allZones = [zone("a", "alpha.com", account: "x")]
        XCTAssertFalse(vm.hasMultipleAccounts)
        vm.allZones.append(zone("b", "beta.com", account: "y"))
        XCTAssertTrue(vm.hasMultipleAccounts)
        XCTAssertEqual(vm.accountPurgeTargets.map(\.id), ["x", "y"])
    }
}
