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

    func test_purgeURLs_chunksAt30() async throws {
        let requestCount = CallCounter()
        MockURLProtocol.handler = { _ in
            requestCount.increment()
            return try .fixture("purge_success")
        }
        let urls = (0..<65).map { "https://example.com/\($0).css" }
        let batch = try await makeService().purgeURLs(zoneID: "zone_id_1", urls: urls)
        XCTAssertEqual(requestCount.value, 3, "65 URLs should chunk into 3 requests (30+30+5)")
        XCTAssertEqual(batch.chunks.count, 3)
        XCTAssertTrue(batch.isFullSuccess)
        XCTAssertEqual(batch.successCount, 3)
        XCTAssertEqual(batch.failureCount, 0)
        XCTAssertEqual(batch.chunks.map(\.urlCount), [30, 30, 5])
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
        let urls = (0..<65).map { "https://example.com/\($0).css" }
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
