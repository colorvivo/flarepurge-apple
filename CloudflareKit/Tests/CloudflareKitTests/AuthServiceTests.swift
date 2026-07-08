import XCTest
@testable import CloudflareKit

final class AuthServiceTests: XCTestCase {
    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    func makeService() -> AuthService {
        let session = MockURLProtocol.session()
        let client = APIClient(config: .init(
            session: session,
            rateLimiter: RateLimiter(config: .init(maxRetries: 0, baseDelay: 0, maxDelay: 0, jitterRange: 0...0)),
            tokenProvider: { "test_token" }
        ))
        return AuthService(client: client)
    }

    func test_verify_returnsActiveToken() async throws {
        MockURLProtocol.handler = { _ in try .fixture("token_verify_valid") }
        let verification = try await makeService().verify()
        XCTAssertTrue(verification.isActive)
    }

    func test_listAccounts_decodesList() async throws {
        MockURLProtocol.handler = { _ in try .fixture("accounts") }
        let accounts = try await makeService().listAccounts()
        XCTAssertEqual(accounts.count, 2)
        XCTAssertEqual(accounts.first?.name, "Main account")
    }

    func test_validateAndFetch_combinesBoth() async throws {
        let requestCount = CallCounter()
        MockURLProtocol.handler = { request in
            requestCount.increment()
            if request.url?.path.contains("tokens/verify") == true {
                return try .fixture("token_verify_valid")
            }
            return try .fixture("accounts")
        }
        let result = try await makeService().validateAndFetchAccounts()
        XCTAssertTrue(result.verification.isActive)
        XCTAssertEqual(result.accounts.count, 2)
        XCTAssertEqual(requestCount.value, 2)
    }

    func test_deriveAccounts_dedupesAndSorts() {
        let zones = [
            Zone(id: "z1", name: "a.com", status: "active", accountID: "acc1", accountName: "B org"),
            Zone(id: "z2", name: "b.com", status: "active", accountID: "acc1", accountName: "B org"),
            Zone(id: "z3", name: "c.com", status: "active", accountID: "acc2", accountName: "A org")
        ]
        let accounts = AuthService.deriveAccounts(fromZones: zones)
        XCTAssertEqual(accounts.map(\.id), ["acc2", "acc1"])
        XCTAssertEqual(accounts.map(\.name), ["A org", "B org"])
    }
}
