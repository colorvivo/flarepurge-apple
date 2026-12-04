import XCTest
@testable import CloudflareKit

/// Thread-safe log of the waits a test asked for.
final class WaitLog: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [TimeInterval] = []
    var all: [TimeInterval] { lock.lock(); defer { lock.unlock() }; return values }
    func add(_ value: TimeInterval) { lock.lock(); values.append(value); lock.unlock() }
}

final class PurgeLimitsTests: XCTestCase {
    func testOneHundredAndOneItemsAreTwoRequests() {
        let batches = PurgeLimits.batches(Array(0..<101))
        XCTAssertEqual(PurgeLimits.maxItemsPerRequest, 100)
        XCTAssertEqual(batches.map(\.count), [100, 1])
        XCTAssertEqual(batches.flatMap { $0 }, Array(0..<101), "Order kept, nothing lost")
        XCTAssertEqual(PurgeLimits.batches([Int]()).count, 0)
        XCTAssertEqual(PurgeLimits.batches(Array(0..<100)).count, 1)
    }
}

final class PurgeRateLimitPolicyTests: XCTestCase {
    func testRateLimitsAre429And1134() {
        XCTAssertTrue(PurgeRateLimit.rateLimitWait(for: .rateLimited(retryAfter: 3)).isRateLimit)
        XCTAssertEqual(PurgeRateLimit.rateLimitWait(for: .rateLimited(retryAfter: 3)).retryAfter, 3)
        XCTAssertTrue(PurgeRateLimit.rateLimitWait(for: .serverError(statusCode: 400, cfCode: 1134, message: nil)).isRateLimit)
        XCTAssertFalse(PurgeRateLimit.rateLimitWait(for: .serverError(statusCode: 400, cfCode: 1092, message: nil)).isRateLimit)
        XCTAssertFalse(PurgeRateLimit.rateLimitWait(for: .timeout).isRateLimit)
    }

    func testWaitsFollowRetryAfterOrThePlan() {
        XCTAssertEqual(PurgeRateLimit.secondsToWait(after: CloudflareAPIError.rateLimited(retryAfter: 7), planName: "Free Website", attempt: 0), 7)
        XCTAssertEqual(PurgeRateLimit.secondsToWait(after: CloudflareAPIError.rateLimited(retryAfter: nil), planName: "Free Website", attempt: 0), 12)
        XCTAssertEqual(PurgeRateLimit.secondsToWait(after: CloudflareAPIError.rateLimited(retryAfter: nil), planName: nil, attempt: 0), 12)
        XCTAssertEqual(PurgeRateLimit.secondsToWait(after: CloudflareAPIError.rateLimited(retryAfter: nil), planName: "Business Plan", attempt: 0), 1)
        XCTAssertEqual(PurgeRateLimit.secondsToWait(after: CloudflareAPIError.rateLimited(retryAfter: 0), planName: nil, attempt: 0), 1,
                       "Never hammer Cloudflare with a zero wait")
    }

    func testWaitCapsMatchTheOtherApps() {
        // Same caps in Apple, Android and Windows: 5 waits of at most 2 minutes.
        XCTAssertEqual(PurgeRateLimit.maxWaitsPerRequest, 5)
        XCTAssertEqual(PurgeRateLimit.longestWait, 120)
        XCTAssertEqual(PurgeRateLimit.secondsToWait(after: CloudflareAPIError.rateLimited(retryAfter: 120), planName: nil, attempt: 4), 120)
        XCTAssertNil(PurgeRateLimit.secondsToWait(after: CloudflareAPIError.rateLimited(retryAfter: 121), planName: nil, attempt: 0))
        XCTAssertNil(PurgeRateLimit.secondsToWait(after: CloudflareAPIError.rateLimited(retryAfter: 1), planName: nil, attempt: 5))
    }

    func testGivesUpOnLongWaitsTooManyWaitsAndOtherErrors() {
        XCTAssertNil(PurgeRateLimit.secondsToWait(after: CloudflareAPIError.rateLimited(retryAfter: PurgeRateLimit.longestWait + 1),
                                                  planName: nil, attempt: 0))
        XCTAssertNil(PurgeRateLimit.secondsToWait(after: CloudflareAPIError.rateLimited(retryAfter: 1),
                                                  planName: nil, attempt: PurgeRateLimit.maxWaitsPerRequest))
        XCTAssertNil(PurgeRateLimit.secondsToWait(after: CloudflareAPIError.forbidden(missingScope: nil), planName: nil, attempt: 0))
        XCTAssertNil(PurgeRateLimit.secondsToWait(after: CancellationError(), planName: nil, attempt: 0))
    }

    func testPerformWaitsThenSendsAgain() async throws {
        let waits = WaitLog()
        let attempts = CallCounter()
        let value = try await PurgeRateLimit.perform(planName: "Free Website", wait: { waits.add($0) }) { () async throws -> String in
            attempts.increment()
            if attempts.value == 1 { throw CloudflareAPIError.serverError(statusCode: 429, cfCode: 1134, message: nil) }
            return "ok"
        }
        XCTAssertEqual(value, "ok")
        XCTAssertEqual(waits.all, [12])
        XCTAssertEqual(attempts.value, 2)
    }

    func testACancelledWaitIsACancelledRequest() async {
        do {
            _ = try await PurgeRateLimit.perform(planName: nil, wait: { _ in throw CancellationError() }) { () async throws -> String in
                throw CloudflareAPIError.rateLimited(retryAfter: 30)
            }
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? CloudflareAPIError, .cancelled)
        }
    }
}

final class APIClientRateLimitMappingTests: XCTestCase {
    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    private func client() -> APIClient {
        APIClient(config: .init(
            session: MockURLProtocol.session(),
            rateLimiter: RateLimiter(config: .init(maxRetries: 0, baseDelay: 0, maxDelay: 0, jitterRange: 0...0)),
            tokenProvider: { "test_token" }
        ))
    }

    private func error(status: Int, headers: [String: String] = [:], body: String = "") async -> CloudflareAPIError? {
        MockURLProtocol.handler = { _ in .json(Data(body.utf8), status: status, headers: headers) }
        do {
            _ = try await client().postData("/zones/z/purge_cache", json: Data("{}".utf8), retryingRateLimits: false)
            return nil
        } catch {
            return error as? CloudflareAPIError
        }
    }

    func test429WithRetryAfter() async {
        let mapped = await error(status: 429, headers: ["Retry-After": "9"])
        XCTAssertEqual(mapped, .rateLimited(retryAfter: 9))
    }

    func test429WithARatelimitHeaderOnly() async {
        let mapped = await error(status: 429, headers: ["Ratelimit": "\"purge\";r=0;t=21"])
        XCTAssertEqual(mapped, .rateLimited(retryAfter: 21))
    }

    func test429WithoutAnyHint() async {
        let mapped = await error(status: 429)
        XCTAssertEqual(mapped, .rateLimited(retryAfter: nil))
    }

    func testError1134IsARateLimitWhateverTheStatus() async {
        let body = #"{"success":false,"errors":[{"code":1134,"message":"Rate limit reached"}],"messages":[],"result":null}"#
        let mapped = await error(status: 400, body: body)
        XCTAssertEqual(mapped, .rateLimited(retryAfter: nil))
    }

    func testOtherErrorsAreUnchanged() async {
        let body = #"{"success":false,"errors":[{"code":1092,"message":"bad"}],"messages":[],"result":null}"#
        let mapped = await error(status: 400, body: body)
        XCTAssertEqual(mapped, .serverError(statusCode: 400, cfCode: 1092, message: "bad"))
    }
}

final class CacheServiceRateLimitTests: XCTestCase {
    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    private func service(waits: WaitLog, cancel: Bool = false, plan: String? = "Free Website") -> CacheService {
        let client = APIClient(config: .init(
            session: MockURLProtocol.session(),
            // Silent retries would hide the wait; the service must not use them.
            rateLimiter: RateLimiter(config: .init(maxRetries: 4, baseDelay: 0, maxDelay: 0, jitterRange: 0...0)),
            tokenProvider: { "test_token" }
        ))
        return CacheService(client: client, waiting: .init(
            planName: { _ in plan },
            wait: { _, seconds in
                waits.add(seconds)
                if cancel { throw CancellationError() }
            }
        ))
    }

    func testPurgeEverythingWaitsVisiblyAndResumes() async throws {
        let calls = CallCounter()
        MockURLProtocol.handler = { _ in
            calls.increment()
            if calls.value == 1 { return .init(statusCode: 429, headers: ["Retry-After": "5"], body: Data()) }
            return try .fixture("purge_success")
        }
        let waits = WaitLog()
        let result = try await service(waits: waits).purgeEverything(zoneID: "z")
        XCTAssertEqual(result.id, "purge_id_abc123")
        XCTAssertEqual(waits.all, [5])
        XCTAssertEqual(calls.value, 2, "One 429, one retry after the visible wait")
    }

    func testCancellingTheWaitLeavesThePurgeUndone() async {
        MockURLProtocol.handler = { _ in .init(statusCode: 429, headers: [:], body: Data()) }
        let waits = WaitLog()
        do {
            _ = try await service(waits: waits, cancel: true).purgeEverything(zoneID: "z")
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? CloudflareAPIError, .cancelled)
        }
        XCTAssertEqual(waits.all, [12], "Free plan default when Cloudflare gives no Retry-After")
    }

    func testCancelledURLBatchesStayRetryableAndAreNotSent() async throws {
        let calls = CallCounter()
        MockURLProtocol.handler = { _ in
            calls.increment()
            return .init(statusCode: 429, headers: ["Retry-After": "3"], body: Data())
        }
        let urls = (0..<101).map { "https://example.com/\($0)" }
        let batch = try await service(waits: WaitLog(), cancel: true).purgeURLs(zoneID: "z", urls: urls)
        XCTAssertEqual(calls.value, 1, "After a cancelled wait the second request is not sent")
        XCTAssertEqual(batch.chunks.map(\.failure), [.cancelled, .cancelled])
        XCTAssertEqual(batch.failureCount, 2)
    }

    func testARateLimitThatOutlastsTheWaitsStopsTheRest() async throws {
        let calls = CallCounter()
        MockURLProtocol.handler = { _ in
            calls.increment()
            return .init(statusCode: 429, headers: ["Retry-After": "1"], body: Data())
        }
        let waits = WaitLog()
        let urls = (0..<150).map { "https://example.com/\($0)" }
        let batch = try await service(waits: waits).purgeURLs(zoneID: "z", urls: urls)
        XCTAssertEqual(waits.all.count, PurgeRateLimit.maxWaitsPerRequest)
        XCTAssertEqual(calls.value, PurgeRateLimit.maxWaitsPerRequest + 1)
        XCTAssertEqual(batch.chunks.map(\.failure), [.rateLimited(retryAfter: 1), .rateLimited(retryAfter: 1)])
    }
}

@MainActor
final class PurgeRateLimitWaiterTests: XCTestCase {
    func testShowsWhenItResumesAndCancelEndsTheWait() async throws {
        let start = Date(timeIntervalSince1970: 1_000)
        // The clock is fake; the sleep only ends when cancelled.
        let waiter = PurgeRateLimitWaiter(sleep: { _ in try await Task.sleep(for: .seconds(3_600)) }, now: { start })
        XCTAssertFalse(waiter.isWaiting)
        let waiting = Task { try await waiter.wait(42) }
        while !waiter.isWaiting { await Task.yield() }
        XCTAssertEqual(waiter.resumeAt, start.addingTimeInterval(42))
        XCTAssertEqual(waiter.waitingCount, 1)
        waiter.cancelAll()
        do {
            try await waiting.value
            XCTFail("A cancelled wait throws")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertNil(waiter.resumeAt)
        XCTAssertEqual(waiter.waitingCount, 0)
    }

    func testAWaitThatEndsResumes() async throws {
        let waiter = PurgeRateLimitWaiter(sleep: { _ in }, now: Date.init)
        try await waiter.wait(5)
        XCTAssertFalse(waiter.isWaiting)
    }

    func testCancellingTheCallerCancelsTheWait() async {
        let waiter = PurgeRateLimitWaiter(sleep: { _ in try await Task.sleep(for: .seconds(3_600)) })
        let waiting = Task { try await waiter.wait(42) }
        while !waiter.isWaiting { await Task.yield() }
        waiting.cancel()
        let result = await waiting.result
        if case .success = result { XCTFail("Expected a cancellation") }
        XCTAssertFalse(waiter.isWaiting)
    }
}

@MainActor
final class PurgeBatchRunnerTests: XCTestCase {
    func testOneHundredAndOneItemsWaitOnceAndFinish() async {
        let waits = WaitLog()
        var sent: [[String]] = []
        var failNext = true
        let runner = PurgeBatchRunner(sleep: { waits.add($0) })
        let items = (1...101).map { "u\($0)" }
        let report = await runner.run(PurgeLimits.batches(items), planName: "Free Website") { batch, index in
            if index == 1 && failNext {
                failNext = false
                throw CloudflareAPIError.rateLimited(retryAfter: 4)
            }
            sent.append(batch)
            return "id\(index)"
        }
        XCTAssertTrue(report.isFullSuccess)
        XCTAssertEqual(sent.map(\.count), [100, 1])
        XCTAssertEqual(report.outcomes.map(\.requestID), ["id0", "id1"])
        XCTAssertEqual(waits.all, [4])
        if case .finished = runner.phase {} else { XCTFail("Runner should be finished") }
    }

    func testCancelDuringAWaitLeavesTheRestPending() async {
        let start = Date(timeIntervalSince1970: 50)
        var phases: [PurgeBatchRunner.Phase] = []
        var runner: PurgeBatchRunner!
        runner = PurgeBatchRunner(sleep: { _ in
            await MainActor.run {
                phases.append(runner.phase)
                runner.cancel()
            }
            try Task.checkCancellation()
        }, now: { start })
        let items = (1...150).map { "u\($0)" }
        let report = await runner.run(PurgeLimits.batches(items), planName: nil) { _, _ in
            throw CloudflareAPIError.serverError(statusCode: 429, cfCode: 1134, message: nil)
        }
        XCTAssertEqual(phases, [.waiting(until: start.addingTimeInterval(12), batch: 1, of: 2)])
        XCTAssertTrue(report.cancelled)
        XCTAssertNil(report.firstFailure, "Stopping is not a failure")
        XCTAssertEqual(report.pendingItems, items)
    }

    func testAnAuthErrorStopsTheRun() async {
        var calls = 0
        let runner = PurgeBatchRunner(sleep: { _ in })
        let report = await runner.run([["a"], ["b"]], planName: nil) { _, _ in
            calls += 1
            throw CloudflareAPIError.forbidden(missingScope: nil)
        }
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(report.outcomes.map(\.notSent), [false, true])
    }

    func testRequestIDIsReadFromTheAnswer() {
        let data = Data(#"{"success":true,"errors":[],"messages":[],"result":{"id":"abc"}}"#.utf8)
        XCTAssertEqual(PurgeBatchRunner.requestID(in: data), "abc")
        XCTAssertNil(PurgeBatchRunner.requestID(in: Data("{}".utf8)))
    }
}
