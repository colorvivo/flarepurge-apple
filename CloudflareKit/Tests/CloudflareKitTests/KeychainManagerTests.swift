import XCTest
@testable import CloudflareKit

final class EphemeralKeychainTests: XCTestCase {
    func test_saveAndLoad() throws {
        let keychain = EphemeralKeychain()
        try keychain.save(token: "abc", forAccount: "account_1")
        XCTAssertEqual(try keychain.loadToken(forAccount: "account_1"), "abc")
    }

    func test_loadMissingReturnsNil() throws {
        let keychain = EphemeralKeychain()
        XCTAssertNil(try keychain.loadToken(forAccount: "unknown"))
    }

    func test_delete() throws {
        let keychain = EphemeralKeychain()
        try keychain.save(token: "abc", forAccount: "account_1")
        try keychain.delete(account: "account_1")
        XCTAssertNil(try keychain.loadToken(forAccount: "account_1"))
    }

    func test_listAccounts() throws {
        let keychain = EphemeralKeychain()
        try keychain.save(token: "abc", forAccount: "account_1")
        try keychain.save(token: "def", forAccount: "account_2")
        let accounts = try keychain.listAccounts().sorted()
        XCTAssertEqual(accounts, ["account_1", "account_2"])
    }

    func test_updateOverwritesToken() throws {
        let keychain = EphemeralKeychain()
        try keychain.save(token: "abc", forAccount: "account_1")
        try keychain.save(token: "xyz", forAccount: "account_1")
        XCTAssertEqual(try keychain.loadToken(forAccount: "account_1"), "xyz")
    }
}

final class RateLimiterTests: XCTestCase {
    func test_backoffIncreasesExponentially() async {
        let limiter = RateLimiter(config: .init(maxRetries: 3, baseDelay: 1.0, maxDelay: 60.0, jitterRange: 0...0))
        let d0 = await limiter.backoffDelay(attempt: 0, retryAfter: nil)
        let d1 = await limiter.backoffDelay(attempt: 1, retryAfter: nil)
        let d2 = await limiter.backoffDelay(attempt: 2, retryAfter: nil)
        XCTAssertLessThan(d0, d1)
        XCTAssertLessThan(d1, d2)
    }

    func test_respectsRetryAfter() async {
        let limiter = RateLimiter()
        let delay = await limiter.backoffDelay(attempt: 0, retryAfter: 5.0)
        XCTAssertEqual(delay, 5.0, accuracy: 0.01)
    }

    func test_shouldRetryRespectsMaxRetries() async {
        let limiter = RateLimiter(config: .init(maxRetries: 2, baseDelay: 1, maxDelay: 1, jitterRange: 0...0))
        let retriable = await limiter.shouldRetry(attempt: 0, error: .networkUnavailable)
        XCTAssertTrue(retriable)
        let exhausted = await limiter.shouldRetry(attempt: 2, error: .networkUnavailable)
        XCTAssertFalse(exhausted)
    }

    func test_nonRetriableErrorsAreNotRetried() async {
        let limiter = RateLimiter()
        let shouldRetry = await limiter.shouldRetry(attempt: 0, error: .unauthorized(.invalid))
        XCTAssertFalse(shouldRetry)
    }
}
