import XCTest
@testable import FlarePurge
import CloudflareKit

@MainActor
final class BulkPurgeCoordinatorTests: XCTestCase {
    private func makeZones(count: Int) -> [Zone] {
        (0..<count).map { i in
            Zone(
                id: "zone_\(i)",
                name: "zone\(i).test",
                status: "active",
                nameServers: [],
                accountID: "account_1",
                accountName: "Account"
            )
        }
    }

    func test_retry_purgesOnlyTheFailedZones() async {
        let cacheService = MockCacheService()
        let attempts = AttemptLog()
        cacheService.purgeEverythingHandler = { zoneID in
            let n = attempts.record(zoneID)
            if zoneID == "zone_2" && n == 1 { throw CloudflareAPIError.timeout }
            return CachePurgeResult(id: "purge_\(zoneID)")
        }
        let coordinator = BulkPurgeCoordinator(cacheService: cacheService, maxConcurrent: 2)
        coordinator.prepare(zones: makeZones(count: 4))
        XCTAssertEqual(coordinator.pendingCount, 4)

        await coordinator.run()
        XCTAssertEqual(coordinator.successCount, 3)
        XCTAssertEqual(coordinator.failureCount, 1)

        coordinator.prepareRetry()
        XCTAssertEqual(coordinator.pendingCount, 1)
        await coordinator.run()
        XCTAssertEqual(coordinator.successCount, 4)
        XCTAssertEqual(coordinator.failureCount, 0)
        XCTAssertEqual(attempts.total, 5, "Only the failed zone is purged again")
    }

    func test_run_allZonesSucceed_marksAllSucceeded() async {
        let cacheService = MockCacheService()
        cacheService.purgeEverythingHandler = { zoneID in
            CachePurgeResult(id: "purge_\(zoneID)")
        }
        let coordinator = BulkPurgeCoordinator(cacheService: cacheService, maxConcurrent: 4)
        coordinator.prepare(zones: makeZones(count: 10))

        await coordinator.run()

        XCTAssertEqual(coordinator.successCount, 10)
        XCTAssertEqual(coordinator.failureCount, 0)
        XCTAssertEqual(coordinator.pendingCount, 0)
        XCTAssertFalse(coordinator.isRunning)
    }

    func test_run_someZonesFail_reportsMixedOutcomes() async {
        let cacheService = MockCacheService()
        cacheService.purgeEverythingHandler = { zoneID in
            // Fail every even-indexed zone.
            let index = Int(zoneID.split(separator: "_").last ?? "0") ?? 0
            if index % 2 == 0 {
                throw CloudflareAPIError.rateLimited(retryAfter: nil)
            }
            return CachePurgeResult(id: "purge_\(zoneID)")
        }
        let coordinator = BulkPurgeCoordinator(cacheService: cacheService, maxConcurrent: 3)
        coordinator.prepare(zones: makeZones(count: 10))

        await coordinator.run()

        XCTAssertEqual(coordinator.successCount, 5)
        XCTAssertEqual(coordinator.failureCount, 5)
        XCTAssertEqual(coordinator.pendingCount, 0)
    }

    func test_run_doesNotExceedMaxConcurrentZones() async {
        let cacheService = MockCacheService()
        let inFlight = InFlightCounter()
        cacheService.purgeEverythingHandler = { zoneID in
            await inFlight.enter()
            try? await Task.sleep(nanoseconds: 5_000_000)
            await inFlight.exit()
            return CachePurgeResult(id: "purge_\(zoneID)")
        }
        let coordinator = BulkPurgeCoordinator(cacheService: cacheService, maxConcurrent: 3)
        coordinator.prepare(zones: makeZones(count: 12))

        await coordinator.run()

        let peak = await inFlight.peak
        XCTAssertLessThanOrEqual(peak, 3, "Peak concurrent tasks must not exceed maxConcurrent")
        XCTAssertEqual(coordinator.successCount, 12)
    }
}

private actor InFlightCounter {
    private var current = 0
    private(set) var peak = 0

    func enter() {
        current += 1
        if current > peak { peak = current }
    }
    func exit() {
        current -= 1
    }
}

private final class AttemptLog: @unchecked Sendable {
    private let lock = NSLock()
    private var counts: [String: Int] = [:]

    func record(_ id: String) -> Int {
        lock.lock(); defer { lock.unlock() }
        counts[id, default: 0] += 1
        return counts[id]!
    }

    var total: Int {
        lock.lock(); defer { lock.unlock() }
        return counts.values.reduce(0, +)
    }
}
