import XCTest
@testable import FlarePurge
import CloudflareKit

final class ZoneCacheTests: XCTestCase {
    private var scratchDir: URL!

    override func setUp() {
        super.setUp()
        scratchDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZoneCacheTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        if let scratchDir {
            try? FileManager.default.removeItem(at: scratchDir)
        }
        super.tearDown()
    }

    private func makeZones(_ names: [String]) -> [Zone] {
        names.enumerated().map { i, name in
            Zone(
                id: "zone_\(i)",
                name: name,
                status: "active",
                nameServers: ["a.ns.test", "b.ns.test"],
                accountID: "acc_\(i % 2)",
                accountName: "Account \(i % 2)"
            )
        }
    }

    func test_save_thenLoad_roundTripsZonesAndDate() throws {
        let cache = FileZoneCache(directory: scratchDir)
        let zones = makeZones(["example.com", "test.org"])
        let before = Date()

        try cache.save(accountID: "acct_1", zones: zones)

        let cached = cache.load(accountID: "acct_1")
        XCTAssertNotNil(cached)
        XCTAssertEqual(cached?.zones, zones)
        // ISO-8601 date encoding is second-precision, so allow a 2s window
        // around the save moment in either direction.
        let fetchedAt = try XCTUnwrap(cached?.fetchedAt)
        XCTAssertLessThan(abs(fetchedAt.timeIntervalSince(before)), 2,
                          "fetchedAt should be close to the save time")
    }

    func test_load_missingFile_returnsNil() {
        let cache = FileZoneCache(directory: scratchDir)
        XCTAssertNil(cache.load(accountID: "acct_unknown"))
    }

    func test_save_overwritesPreviousEntry() throws {
        let cache = FileZoneCache(directory: scratchDir)
        try cache.save(accountID: "acct_1", zones: makeZones(["first.com"]))
        try cache.save(accountID: "acct_1", zones: makeZones(["second.com", "third.com"]))

        let cached = cache.load(accountID: "acct_1")
        XCTAssertEqual(cached?.zones.map(\.name), ["second.com", "third.com"])
    }

    func test_invalidate_removesCacheFile() throws {
        let cache = FileZoneCache(directory: scratchDir)
        try cache.save(accountID: "acct_1", zones: makeZones(["example.com"]))
        XCTAssertNotNil(cache.load(accountID: "acct_1"))

        cache.invalidate(accountID: "acct_1")
        XCTAssertNil(cache.load(accountID: "acct_1"))
    }

    func test_differentAccounts_haveIndependentCaches() throws {
        let cache = FileZoneCache(directory: scratchDir)
        try cache.save(accountID: "acct_1", zones: makeZones(["one.com"]))
        try cache.save(accountID: "acct_2", zones: makeZones(["two.com", "three.com"]))

        XCTAssertEqual(cache.load(accountID: "acct_1")?.zones.count, 1)
        XCTAssertEqual(cache.load(accountID: "acct_2")?.zones.count, 2)

        cache.invalidate(accountID: "acct_1")
        XCTAssertNil(cache.load(accountID: "acct_1"))
        XCTAssertNotNil(cache.load(accountID: "acct_2"), "invalidate must not touch other accounts")
    }

    func test_zoneRoundTripPreservesAccountMetadata() throws {
        // Zone has a custom init(from:) that unpacks `account.{id,name}`.
        // Adding encode(to:) completes the Codable roundtrip — this test
        // guards against a future change that drops the nested container.
        let cache = FileZoneCache(directory: scratchDir)
        let zone = Zone(
            id: "z1",
            name: "example.com",
            status: "active",
            nameServers: ["ns1"],
            accountID: "acct_x",
            accountName: "Main Account"
        )
        try cache.save(accountID: "acct_any", zones: [zone])
        let reloaded = cache.load(accountID: "acct_any")?.zones.first
        XCTAssertEqual(reloaded?.accountID, "acct_x")
        XCTAssertEqual(reloaded?.accountName, "Main Account")
    }
}
