import XCTest
@testable import CloudflareKit

final class CacheServiceTests: XCTestCase {
    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    func makeService() -> CacheService {
        let session = MockURLProtocol.session()
        let client = APIClient(config: .init(
            session: session,
            rateLimiter: RateLimiter(config: .init(maxRetries: 0, baseDelay: 0, maxDelay: 0, jitterRange: 0...0)),
            tokenProvider: { "test_token" }
        ))
        return CacheService(client: client)
    }

    func test_purgeEverything_sendsCorrectBody() async throws {
        let captured = CapturedValue<Data?>()
        MockURLProtocol.handler = { request in
            captured.value = request.body
            return try .fixture("purge_success")
        }
        let result = try await makeService().purgeEverything(zoneID: "zone_id_1")
        XCTAssertEqual(result.id, "purge_id_abc123")
        let body = try XCTUnwrap(captured.value ?? nil)
        let decoded = try JSONDecoder().decode([String: Bool].self, from: body)
        XCTAssertEqual(decoded["purge_everything"], true)
    }

    func test_purgeURLs_rejectsEmpty() async throws {
        do {
            _ = try await makeService().purgeURLs(zoneID: "zone_id_1", urls: [])
            XCTFail("Expected error")
        } catch let error as CloudflareAPIError {
            guard case .unknown = error else {
                XCTFail("Unexpected error: \(error)")
                return
            }
        }
    }

    func test_purgeURLs_chunksAt100() async throws {
        let requestCount = CallCounter()
        MockURLProtocol.handler = { _ in
            requestCount.increment()
            return try .fixture("purge_success")
        }
        let urls = (0..<101).map { "https://example.com/\($0).css" }
        let batch = try await makeService().purgeURLs(zoneID: "zone_id_1", urls: urls)
        XCTAssertEqual(CacheService.maxURLsPerRequest, 100)
        XCTAssertEqual(requestCount.value, 2, "101 URLs should chunk into 2 requests (100+1)")
        XCTAssertEqual(batch.chunks.count, 2)
        XCTAssertTrue(batch.isFullSuccess)
        XCTAssertEqual(batch.successCount, 2)
        XCTAssertEqual(batch.failureCount, 0)
        XCTAssertEqual(batch.chunks.map(\.urlCount), [100, 1])
    }

    func test_purgeURLs_partialFailure_reportsPerChunkOutcome() async throws {
        // Second chunk fails with 429; first and third succeed.
        let requestCount = CallCounter()
        MockURLProtocol.handler = { _ in
            let index = requestCount.value
            requestCount.increment()
            if index == 1 {
                return .json(Data("{\"success\":false,\"errors\":[{\"code\":10013,\"message\":\"rate limited\"}]}".utf8), status: 429)
            }
            return try .fixture("purge_success")
        }
        let urls = (0..<205).map { "https://example.com/\($0).css" }
        let batch = try await makeService().purgeURLs(zoneID: "zone_id_1", urls: urls)
        XCTAssertEqual(batch.chunks.count, 3)
        XCTAssertFalse(batch.isFullSuccess)
        XCTAssertEqual(batch.successCount, 2)
        XCTAssertEqual(batch.failureCount, 1)
        XCTAssertEqual(batch.chunks[0].isSuccess, true)
        XCTAssertEqual(batch.chunks[1].isSuccess, false)
        XCTAssertEqual(batch.chunks[2].isSuccess, true)
        XCTAssertNotNil(batch.firstFailure)
    }

    // MARK: - Payload targeting (a wrong purge fails silently and destructively)

    func test_purgeEverything_targetsZonePath_andSendsOnlyPurgeEverything() async throws {
        let captured = CapturedValue<URLRequest?>()
        MockURLProtocol.handler = { request in
            captured.value = request
            return try .fixture("purge_success")
        }
        _ = try await makeService().purgeEverything(zoneID: "zone_XYZ")
        let req = try XCTUnwrap(captured.value ?? nil)
        XCTAssertEqual(req.httpMethod, "POST")
        XCTAssertTrue(req.url?.path.hasSuffix("/zones/zone_XYZ/purge_cache") ?? false,
                      "zone id must be in the request path, got \(req.url?.path ?? "nil")")
        let body = try JSONDecoder().decode(PurgeBody.self, from: try XCTUnwrap(req.body))
        XCTAssertEqual(body.purge_everything, true)
        XCTAssertNil(body.files, "purge_everything must not carry a files list")
        XCTAssertNil(body.hosts, "purge_everything must not carry a hosts list")
    }

    func test_purgeHosts_sendsExactHostsBody_andTargetsZonePath() async throws {
        let captured = CapturedValue<URLRequest?>()
        MockURLProtocol.handler = { request in
            captured.value = request
            return try .fixture("purge_success")
        }
        _ = try await makeService().purgeHosts(zoneID: "zone_id_1", hosts: ["a.example.com", "b.example.com"])
        let req = try XCTUnwrap(captured.value ?? nil)
        XCTAssertTrue(req.url?.path.hasSuffix("/zones/zone_id_1/purge_cache") ?? false)
        let body = try JSONDecoder().decode(PurgeBody.self, from: try XCTUnwrap(req.body))
        XCTAssertEqual(body.hosts, ["a.example.com", "b.example.com"])
        XCTAssertNil(body.purge_everything, "a hosts purge must never set purge_everything")
        XCTAssertNil(body.files)
    }

    func test_purgeURLs_sendsEveryURLExactlyOnce_acrossChunks_andTargetsZonePath() async throws {
        let collector = RequestCollector()
        MockURLProtocol.handler = { request in
            collector.add(request)
            return try .fixture("purge_success")
        }
        let urls = (0..<105).map { "https://example.com/\($0).css" }   // 100 + 5 → 2 chunks
        _ = try await makeService().purgeURLs(zoneID: "zone_id_1", urls: urls)

        let requests = collector.requests
        XCTAssertEqual(requests.count, 2)
        var sent: [String] = []
        for req in requests {
            XCTAssertTrue(req.url?.path.hasSuffix("/zones/zone_id_1/purge_cache") ?? false)
            let body = try JSONDecoder().decode(PurgeBody.self, from: try XCTUnwrap(req.body))
            XCTAssertNil(body.purge_everything, "a URL purge must never set purge_everything")
            XCTAssertNil(body.hosts)
            sent += try XCTUnwrap(body.files)
        }
        // The exact set the user selected must be sent — nothing dropped, duplicated, or altered.
        XCTAssertEqual(sent.sorted(), urls.sorted())
        XCTAssertEqual(sent.count, 105)
    }
}

/// Mirrors the JSON that `CachePurgeRequest` encodes, so tests assert on the
/// wire payload rather than trusting the model.
private struct PurgeBody: Decodable {
    let purge_everything: Bool?
    let files: [String]?
    let hosts: [String]?
}

/// Thread-safe accumulator for capturing every chunked request in a purge.
final class RequestCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [URLRequest] = []
    func add(_ request: URLRequest) { lock.lock(); _requests.append(request); lock.unlock() }
    var requests: [URLRequest] { lock.lock(); defer { lock.unlock() }; return _requests }
}

extension URLRequest {
    var body: Data? {
        if let httpBody { return httpBody }
        guard let stream = httpBodyStream else { return nil }
        var data = Data()
        stream.open()
        let bufferSize = 4096
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer {
            buffer.deallocate()
            stream.close()
        }
        while stream.hasBytesAvailable {
            let read = stream.read(buffer, maxLength: bufferSize)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
}
