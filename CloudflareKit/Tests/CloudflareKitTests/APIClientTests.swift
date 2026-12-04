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

    /// Purge answers a bad token with 401 + 10000 ("Authentication error"):
    /// that is the same invalid token, never an expired one.
    func test_purgeAuthenticationErrorMapsToInvalidToken() async throws {
        MockURLProtocol.handler = { _ in
            .json(Data(#"{"success":false,"errors":[{"code":10000,"message":"Authentication error"}],"messages":[],"result":null}"#.utf8), status: 401)
        }
        let client = makeClient()
        do {
            let _: APIResponse<TokenVerification> = try await client.get(Endpoints.verifyToken, queryItems: [])
            XCTFail("Expected error")
        } catch let error as CloudflareAPIError {
            XCTAssertEqual(error, .unauthorized(.invalid))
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

    /// QA 1.8 (2026-12-04): a revoked token made the zone list say "Your
    /// token is missing the required permission: Invalid access token".
    func test_get_forbidden9109InvalidAccessTokenMapsToInvalidToken() async throws {
        MockURLProtocol.handler = { _ in
            .json(Data(#"{"success":false,"errors":[{"code":9109,"message":"Invalid access token"}],"messages":[],"result":null}"#.utf8), status: 403)
        }
        let client = makeClient()
        do {
            let _: APIResponse<[Zone]> = try await client.get(Endpoints.zones, queryItems: [])
            XCTFail("Expected error")
        } catch let error as CloudflareAPIError {
            XCTAssertEqual(error, .unauthorized(.invalid))
            XCTAssertEqual(error.errorDescription, String(localized: CloudflareAPIError.unauthorized(.invalid).userMessage))
        }
    }

    func test_forbiddenError_tellsInvalidTokenFromMissingPermission() {
        func map(_ json: String) -> CloudflareAPIError {
            APIClient.forbiddenError(data: Data(json.utf8))
        }
        XCTAssertEqual(map(#"{"errors":[{"code":1000,"message":"Invalid API Token"}]}"#), .unauthorized(.invalid))
        XCTAssertEqual(map(#"{"errors":[{"code":9109,"message":"Invalid access token"}]}"#), .unauthorized(.invalid))
        XCTAssertEqual(map(#"{"errors":[{"code":9109,"message":"Unauthorized to access requested resource"}]}"#),
                       .forbidden(missingScope: nil))
        XCTAssertEqual(map(#"{"errors":[{"code":10000,"message":"Authentication error"}]}"#),
                       .forbidden(missingScope: "Authentication error"))
        XCTAssertEqual(map("not json"), .forbidden(missingScope: nil))
    }

    /// A token that is not valid header text never leaves the device.
    func test_invalidTokenCharactersAreNeverSent() async throws {
        let callCount = CallCounter()
        MockURLProtocol.handler = { _ in
            callCount.increment()
            return try .fixture("token_verify_valid")
        }
        let client = makeClient(token: "abc٣def")
        do {
            let _: APIResponse<TokenVerification> = try await client.get(Endpoints.verifyToken, queryItems: [])
            XCTFail("Expected error")
        } catch let error as CloudflareAPIError {
            XCTAssertEqual(error, .unauthorized(.invalid))
        }
        XCTAssertEqual(callCount.value, 0)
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

extension APIClientTests {
    func test_postData_returnsTheRawBodyAndSendsJSON() async throws {
        let captured = CapturedValue<URLRequest>()
        let reply = Data(#"{"data":{"ok":true}}"#.utf8)
        MockURLProtocol.handler = { request in
            captured.value = request
            return .json(reply)
        }
        let client = makeClient(token: "secret_123")
        let data = try await client.postData("/zones/abc/some_endpoint", json: Data("{}".utf8), retryingRateLimits: false)
        XCTAssertEqual(data, reply)
        XCTAssertEqual(captured.value?.httpMethod, "POST")
        XCTAssertEqual(captured.value?.url?.path, "/client/v4/zones/abc/some_endpoint")
        XCTAssertEqual(captured.value?.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(captured.value?.value(forHTTPHeaderField: "Authorization"), "Bearer secret_123")
    }

    func test_postData_withoutRateLimitRetriesThrowsTheFirst429() async throws {
        let callCount = CallCounter()
        MockURLProtocol.handler = { _ in
            callCount.increment()
            return .init(statusCode: 429, headers: ["Retry-After": "7"], body: Data())
        }
        let client = makeClient()
        do {
            _ = try await client.postData("/zones/abc/x", json: Data("{}".utf8), retryingRateLimits: false)
            XCTFail("Expected error")
        } catch let error as CloudflareAPIError {
            XCTAssertEqual(error, .rateLimited(retryAfter: 7))
            XCTAssertEqual(callCount.value, 1, "A 429 must come back at once")
        }
    }

    func test_postData_withRateLimitRetriesRetries() async throws {
        let callCount = CallCounter()
        MockURLProtocol.handler = { _ in
            callCount.increment()
            return .init(statusCode: 429, headers: ["Retry-After": "0"], body: Data())
        }
        let client = makeClient()
        do {
            _ = try await client.postData("/zones/abc/x", json: Data("{}".utf8), retryingRateLimits: true)
            XCTFail("Expected error")
        } catch let error as CloudflareAPIError {
            guard case .rateLimited = error else { return XCTFail("Unexpected error: \(error)") }
            XCTAssertGreaterThan(callCount.value, 1)
        }
    }

    func test_postData_mapsCloudflareErrorsLikePost() async throws {
        MockURLProtocol.handler = { _ in
            .json(Data(#"{"success":false,"errors":[{"code":1092,"message":"Unable to purge"}],"messages":[],"result":null}"#.utf8), status: 400)
        }
        let client = makeClient()
        do {
            _ = try await client.postData("/zones/abc/x", json: Data("{}".utf8), retryingRateLimits: false)
            XCTFail("Expected error")
        } catch let error as CloudflareAPIError {
            XCTAssertEqual(error, .serverError(statusCode: 400, cfCode: 1092, message: "Unable to purge"))
        }
    }
}

extension APIClientTests {
    func test_getData_returnsTheRawBodyOfAGet() async throws {
        let captured = CapturedValue<URLRequest>()
        let reply = Data(#"{"success":true,"result":{"id":"x","value":"on"}}"#.utf8)
        MockURLProtocol.handler = { request in
            captured.value = request
            return .json(reply)
        }
        let client = makeClient(token: "secret_123")
        let data = try await client.getData("/zones/abc/group/item", queryItems: [], retryingRateLimits: false)
        XCTAssertEqual(data, reply)
        XCTAssertEqual(captured.value?.httpMethod, "GET")
        XCTAssertEqual(captured.value?.url?.path, "/client/v4/zones/abc/group/item")
        XCTAssertNil(captured.value?.httpBody)
        XCTAssertEqual(captured.value?.value(forHTTPHeaderField: "Authorization"), "Bearer secret_123")
    }

    func test_getData_mapsA403AndDoesNotRetryA429() async throws {
        MockURLProtocol.handler = { _ in
            .json(Data(#"{"success":false,"errors":[{"code":9109,"message":"Unauthorized to access requested resource"}],"messages":[],"result":null}"#.utf8), status: 403)
        }
        let client = makeClient()
        do {
            _ = try await client.getData("/zones/abc/x", queryItems: [], retryingRateLimits: false)
            XCTFail("Expected error")
        } catch let error as CloudflareAPIError {
            XCTAssertEqual(error, .forbidden(missingScope: nil))
        }

        let callCount = CallCounter()
        MockURLProtocol.handler = { _ in
            callCount.increment()
            return .init(statusCode: 429, headers: ["Retry-After": "3"], body: Data())
        }
        do {
            _ = try await client.getData("/zones/abc/x", queryItems: [], retryingRateLimits: false)
            XCTFail("Expected error")
        } catch let error as CloudflareAPIError {
            XCTAssertEqual(error, .rateLimited(retryAfter: 3))
            XCTAssertEqual(callCount.value, 1)
        }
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
