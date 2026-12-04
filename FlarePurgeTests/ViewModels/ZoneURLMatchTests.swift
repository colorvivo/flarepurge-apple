import XCTest
import CloudflareKit
@testable import FlarePurge

@MainActor
final class ZoneURLMatchTests: XCTestCase {
    private let zones = [
        Zone(id: "1", name: "example.com", status: "active", accountID: "cfA", accountName: "Agency"),
        Zone(id: "2", name: "shop.example.com", status: "active", accountID: "cfB", accountName: "Client"),
    ]
    private let elsewhere = [Zone(id: "9", name: "other.org", status: "active")]

    private func resolve(_ text: String) -> ZoneListViewModel.URLMatch? {
        ZoneListViewModel.resolveURL(search: text, zones: zones,
                                     otherAccounts: { [("acc2", "Second key", self.elsewhere)] })
    }

    func testAPastedURLFindsItsZoneAcrossCloudflareAccounts() {
        XCTAssertEqual(resolve("https://www.example.com/path"), .here(zones[0]))
        XCTAssertEqual(resolve("https://img.shop.example.com/a.png"), .here(zones[1]), "Longest match")
        XCTAssertEqual(resolve("www.example.com"), .here(zones[0]), "A subdomain alone is enough")
    }

    func testAPlainSearchStaysAPlainSearch() {
        XCTAssertNil(resolve("example"))
        XCTAssertNil(resolve("example.com"), "Typing a zone's name filters as before")
        XCTAssertNil(resolve("nothing.test"), "A domain-looking word without a match is just a search")
    }

    func testOtherSavedAccountsAndNoMatch() {
        XCTAssertEqual(resolve("https://www.other.org/x"),
                       .otherAccount(elsewhere[0], accountID: "acc2", accountLabel: "Second key"))
        XCTAssertEqual(resolve("https://unknown.net/x"), .none(host: "unknown.net"))
    }

    func testTheSearchShowsOnlyTheMatchedZone() {
        let state = AppState(
            keychain: EphemeralKeychain(),
            accountStore: InMemoryAccountStore(),
            favoritesRepository: FavoritesRepository(local: VolatileUserDefaults(), cloud: nil),
            zoneCache: InMemoryZoneCache()
        )
        let model = ZoneListViewModel(appState: state)
        model.allZones = zones
        model.searchText = "https://cdn.shop.example.com/app.js?v=2"
        model.applySearchNow()
        XCTAssertEqual(model.filteredZones.map(\.id), ["2"])
        XCTAssertEqual(model.urlMatch, .here(zones[1]))
        model.searchText = "shop"
        model.applySearchNow()
        XCTAssertNil(model.urlMatch)
        XCTAssertEqual(model.filteredZones.map(\.id), ["2"])
    }

    func testSelectivePurgeStartsWithTheURL() {
        var draft = SelectivePurgeDraft(zoneName: "shop.example.com")
        XCTAssertTrue(draft.add("https://cdn.shop.example.com/app.js?v=2").isEmpty)
        XCTAssertEqual(draft.entries, ["https://cdn.shop.example.com/app.js?v=2"])
    }

    func testRemainingInBatchFollowsTheHundred() {
        XCTAssertEqual(SelectivePurgeDraft.remainingInBatch(count: 0), 100)
        XCTAssertEqual(SelectivePurgeDraft.remainingInBatch(count: 30), 70)
        XCTAssertEqual(SelectivePurgeDraft.remainingInBatch(count: 100), 0)
        XCTAssertEqual(SelectivePurgeDraft.remainingInBatch(count: 101), 99)
    }
}
