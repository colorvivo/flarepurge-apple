import XCTest
@testable import FlarePurge
import CloudflareKit

@MainActor
final class PurgeHistoryStoreTests: XCTestCase {
    private var tempURL: URL!

    override func setUp() {
        super.setUp()
        tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("PurgeHistoryStoreTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("purge-history.json")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempURL.deletingLastPathComponent())
        super.tearDown()
    }

    func test_persistsAcrossInstances() async {
        let store = PurgeHistoryStore(fileURL: tempURL)
        store.record(zoneID: "z1", zoneName: "example.com", accountLabel: "Work", kind: .everything)
        store.record(zoneID: "z2", kind: .urls(count: 3), outcome: .failed("Network"))
        await store.flush()

        let reopened = PurgeHistoryStore(fileURL: tempURL)
        XCTAssertEqual(reopened.events.map(\.zoneID), ["z2", "z1"])
        XCTAssertEqual(reopened.events.last?.zoneName, "example.com")
        XCTAssertEqual(reopened.events.last?.accountLabel, "Work")
        XCTAssertEqual(reopened.events.first?.outcome, .failed("Network"))
    }

    func test_keepsAtMost500Events() {
        let store = PurgeHistoryStore(fileURL: nil)
        for i in 0..<(PurgeHistoryStore.maxEvents + 20) {
            store.record(zoneID: "z\(i)", kind: .everything)
        }
        XCTAssertEqual(store.events.count, PurgeHistoryStore.maxEvents)
        XCTAssertEqual(store.events.first?.zoneID, "z\(PurgeHistoryStore.maxEvents + 19)")
    }

    func test_dropsEventsOlderThan90Days() async {
        var now = Date(timeIntervalSince1970: 1_000_000_000)
        let store = PurgeHistoryStore(fileURL: tempURL, now: { now })
        store.record(zoneID: "old", kind: .everything)
        await store.flush()
        now = now.addingTimeInterval(PurgeHistoryStore.maxAge + 60)
        let reopened = PurgeHistoryStore(fileURL: tempURL, now: { now })
        XCTAssertTrue(reopened.events.isEmpty)
    }

    func test_lastSuccessfulPurge_ignoresFailures() {
        var now = Date(timeIntervalSince1970: 1_000_000_000)
        let store = PurgeHistoryStore(fileURL: nil, now: { now })
        store.record(zoneID: "z1", kind: .everything)
        let success = now
        now = now.addingTimeInterval(60)
        store.record(zoneID: "z1", kind: .everything, outcome: .failed("x"))
        XCTAssertEqual(store.lastSuccessfulPurge(zoneID: "z1"), success)
        XCTAssertNil(store.lastSuccessfulPurge(zoneID: "z2"))
    }

    func test_clear_emptiesAndPersists() async {
        let store = PurgeHistoryStore(fileURL: tempURL)
        store.record(zoneID: "z1", kind: .everything)
        store.clear()
        await store.flush()
        XCTAssertTrue(PurgeHistoryStore(fileURL: tempURL).events.isEmpty)
        XCTAssertNil(store.lastSuccessfulPurge(zoneID: "z1"))
    }

    // MARK: - Single recording point

    func test_recordingService_recordsSuccessFailureAndSkipsCancellation() async throws {
        let store = PurgeHistoryStore(fileURL: nil)
        store.rememberNames(of: [Zone(id: "z1", name: "example.com", status: "active", nameServers: [])])
        let mock = MockCacheService()
        let service = HistoryRecordingCacheService(
            inner: mock,
            recorder: AppState.makeHistoryRecorder(history: store, accountLabel: { "Work" })
        )

        _ = try await service.purgeEverything(zoneID: "z1")
        mock.purgeHostsHandler = { _, _ in throw CloudflareAPIError.networkUnavailable }
        _ = try? await service.purgeHosts(zoneID: "z1", hosts: ["a.example.com", "b.example.com"])
        mock.purgeEverythingHandler = { _ in throw CloudflareAPIError.cancelled }
        _ = try? await service.purgeEverything(zoneID: "z1")

        XCTAssertEqual(store.events.count, 2, "A cancelled purge is not recorded")
        XCTAssertEqual(store.events[0].kind, .hosts(count: 2))
        XCTAssertFalse(store.events[0].succeeded)
        XCTAssertEqual(store.events[1].kind, .everything)
        XCTAssertEqual(store.events[1].zoneName, "example.com")
        XCTAssertEqual(store.events[1].accountLabel, "Work")
    }

    func test_recordingService_splitsPartialURLBatches() async throws {
        let store = PurgeHistoryStore(fileURL: nil)
        let mock = MockCacheService()
        mock.purgeURLsHandler = { _, urls in
            CachePurgeBatchResult(chunks: [
                .init(chunkIndex: 0, urlCount: 30, purgeID: "p", failure: nil),
                .init(chunkIndex: 1, urlCount: urls.count - 30, purgeID: nil, failure: .timeout)
            ])
        }
        let service = HistoryRecordingCacheService(
            inner: mock,
            recorder: AppState.makeHistoryRecorder(history: store, accountLabel: { nil })
        )
        let urls = (0..<35).map { "https://example.com/\($0)" }
        _ = try await service.purgeURLs(zoneID: "z1", urls: urls)

        XCTAssertEqual(store.events.map(\.kind), [.urls(count: 5), .urls(count: 30)])
        XCTAssertEqual(store.events.map(\.succeeded), [false, true])
    }

    func test_appStateCacheService_recordsInHistory() async throws {
        let state = AppState(
            keychain: EphemeralKeychain(),
            accountStore: InMemoryAccountStore(),
            apiClient: StubAPIClient(),
            purgeHistory: PurgeHistoryStore(fileURL: nil)
        )
        _ = try? await state.cacheService.purgeEverything(zoneID: "z9")
        XCTAssertEqual(state.purgeHistory.events.first?.zoneID, "z9")
    }
}

/// API client that answers every purge with a failure, enough to prove the
/// app's cache service goes through the history.
private struct StubAPIClient: APIClientProtocol {
    func get<T: Decodable & Sendable>(_ path: String, queryItems: [URLQueryItem]) async throws -> APIResponse<T> {
        throw CloudflareAPIError.networkUnavailable
    }
    func post<Body: Encodable & Sendable, T: Decodable & Sendable>(_ path: String, body: Body) async throws -> APIResponse<T> {
        throw CloudflareAPIError.networkUnavailable
    }
}
