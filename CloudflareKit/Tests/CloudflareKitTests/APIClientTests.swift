import XCTest
@testable import CloudflareKit

final class APIClientTests: XCTestCase {
    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    func makeClient(token: String? = "test_token") -> APIClient {
        let session = MockURLProtocol.session()
        let rateLimiter = RateLimiter(config: .init(maxRetries: 2, baseDelay: 0.01, maxDelay: 0.05, jitterRange: 0...0.01))
        let config = APIClient.Configuration(session: session, rateLimiter: rateLimiter, tokenProvider: { token })
        return APIClient(config: config)
    }

    func test_get_successDecodes() async throws {
        MockURLProtocol.handler = { _ in try .fixture("token_verify_valid") }
        let client = makeClient()
        let response: APIResponse<TokenVerification> = try await client.get(Endpoints.verifyToken, queryItems: [])
        XCTAssertTrue(response.success)
        XCTAssertEqual(response.result?.id, "token_id_abc")
    }

    func test_get_unauthorizedMapsToInvalidToken() async throws {
        MockURLProtocol.handler = { _ in try .fixture("token_verify_invalid", status: 401) }
        let client = makeClient()
        do {
            let _: APIResponse<TokenVerification> = try await client.get(Endpoints.verifyToken, queryItems: [])
            XCTFail("Expected error")
        } catch let error as CloudflareAPIError {
            guard case .unauthorized(.invalid) = error else {
                XCTFail("Unexpected error: \(error)")
                return
            }
        }
    }

    func test_get_forbiddenExposesMissingScope() async throws {
        MockURLProtocol.handler = { _ in try .fixture("forbidden_missing_scope", status: 403) }
        let client = makeClient()
        do {
            let _: APIResponse<TokenVerification> = try await client.get(Endpoints.verifyToken, queryItems: [])
            XCTFail("Expected error")
        } catch let error as CloudflareAPIError {
            guard case .forbidden(let scope) = error else {
                XCTFail("Unexpected error: \(error)")
                return
            }
            XCTAssertNotNil(scope)
            XCTAssertTrue(scope?.contains("Cache Purge") ?? false)
        }
    }

    func test_rateLimited_retriesThenSurfacesError() async throws {
        let callCount = CallCounter()
        MockURLProtocol.handler = { _ in
            callCount.increment()
            return .init(statusCode: 429, headers: ["Retry-After": "0"], body: Data())
        }
        let client = makeClient()
        do {
            let _: APIResponse<TokenVerification> = try await client.get(Endpoints.verifyToken, queryItems: [])
            XCTFail("Expected error")
        } catch let error as CloudflareAPIError {
            guard case .rateLimited = error else {
                XCTFail("Unexpected error: \(error)")
                return
            }
            XCTAssertGreaterThan(callCount.value, 1, "Should have retried at least once")
        }
    }

    func test_includesBearerToken() async throws {
        let capturedAuth = CapturedValue<String?>()
        MockURLProtocol.handler = { request in
            capturedAuth.value = request.value(forHTTPHeaderField: "Authorization")
            return try .fixture("token_verify_valid")
        }
        let client = makeClient(token: "secret_123")
        let _: APIResponse<TokenVerification> = try await client.get(Endpoints.verifyToken, queryItems: [])
        XCTAssertEqual(capturedAuth.value, "Bearer secret_123")
    }

    func test_noTokenSkipsAuthHeader() async throws {
        let capturedAuth = CapturedValue<String?>()
        MockURLProtocol.handler = { request in
            capturedAuth.value = request.value(forHTTPHeaderField: "Authorization")
            return try .fixture("token_verify_valid")
        }
        let client = makeClient(token: nil)
        let _: APIResponse<TokenVerification> = try await client.get(Endpoints.verifyToken, queryItems: [])
        XCTAssertNil(capturedAuth.value ?? nil)
    }
}

final class CallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var _value = 0
    var value: Int { lock.lock(); defer { lock.unlock() }; return _value }
    func increment() { lock.lock(); _value += 1; lock.unlock() }
}

final class CapturedValue<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: T?
    var value: T? {
        get { lock.lock(); defer { lock.unlock() }; return _value }
        set { lock.lock(); _value = newValue; lock.unlock() }
    }
}
