#if os(macOS)
import XCTest
import CloudflareKit

/// Runs inside the signed Debug app (test host), which carries the
/// keychain-access-groups entitlement, so the data protection keychain is
/// really available here — unlike the unsigned `swift test` runner.
/// Opt-in because it touches the login keychain of the machine:
///     TEST_RUNNER_FLAREPURGE_REAL_KEYCHAIN_TEST=1 xcodebuild test ... -only-testing:FlarePurgeTests/KeychainDataProtectionTests
final class KeychainDataProtectionTests: XCTestCase {
    private var service: String!

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["FLAREPURGE_REAL_KEYCHAIN_TEST"] == "1")
        service = "com.colorvivo.flarepurge.tests.\(UUID().uuidString)"
    }

    override func tearDown() {
        if let service {
            try? KeychainManager(options: .init(service: service, useDataProtectionKeychain: false)).deleteAll()
            try? KeychainManager(options: .init(service: service)).deleteAll()
        }
        super.tearDown()
    }

    func test_dataProtectionKeychain_roundTrip() throws {
        let manager = KeychainManager(options: .init(service: service))
        try manager.save(token: "dp-token", forAccount: "cfToken-A")
        XCTAssertEqual(try manager.loadToken(forAccount: "cfToken-A"), "dp-token")
        XCTAssertEqual(try manager.listAccounts(), ["cfToken-A"])
        // Not visible through a legacy (file keychain) query.
        let legacy = KeychainManager(options: .init(service: service, useDataProtectionKeychain: false))
        XCTAssertNil(try legacy.loadToken(forAccount: "cfToken-A"))
        // Regression: a legacy-only delete must not touch the data protection
        // copy (queries without an explicit kSecUseDataProtectionKeychain can
        // match both keychains on macOS — that wiped migrated tokens once).
        try legacy.delete(account: "cfToken-A")
        XCTAssertEqual(try manager.loadToken(forAccount: "cfToken-A"), "dp-token")
        try manager.delete(account: "cfToken-A")
        XCTAssertNil(try manager.loadToken(forAccount: "cfToken-A"))
    }

    func test_legacyItem_isMigrated() throws {
        let legacy = KeychainManager(options: .init(service: service, useDataProtectionKeychain: false))
        try legacy.save(token: "legacy-token", forAccount: "cfToken-B")

        let manager = KeychainManager(options: .init(service: service, legacyFallback: true))
        XCTAssertEqual(manager.migrateLegacyItems(), .init(migrated: 1))
        XCTAssertNil(try legacy.loadToken(forAccount: "cfToken-B"), "Legacy copy removed")
        let dpOnly = KeychainManager(options: .init(service: service))
        XCTAssertEqual(try dpOnly.loadToken(forAccount: "cfToken-B"), "legacy-token")
        // Idempotent.
        XCTAssertEqual(manager.migrateLegacyItems(), .init())
    }
}
#endif
