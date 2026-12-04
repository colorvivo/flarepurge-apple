import XCTest
import Security
@testable import CloudflareKit

/// Store whose individual operations can be made to fail.
private final class FlakyKeychain: KeychainProviding, @unchecked Sendable {
    let inner = EphemeralKeychain()
    var failSave = false
    var failDelete = false
    var corruptReadBack = false

    func save(token: String, forAccount account: String) throws {
        if failSave { throw KeychainError.unhandled(-34018) }
        try inner.save(token: corruptReadBack ? token + "x" : token, forAccount: account)
    }
    func loadToken(forAccount account: String) throws -> String? { try inner.loadToken(forAccount: account) }
    func delete(account: String) throws {
        if failDelete { throw KeychainError.unhandled(errSecInteractionNotAllowed) }
        try inner.delete(account: account)
    }
    func deleteAll() throws { try inner.deleteAll() }
    func listAccounts() throws -> [String] { try inner.listAccounts() }
}

final class KeychainMigrationTests: XCTestCase {
    func test_migratesAndDeletesSource() throws {
        let legacy = EphemeralKeychain()
        let modern = EphemeralKeychain()
        try legacy.save(token: "t1", forAccount: "cfToken-1")
        try legacy.save(token: "t2", forAccount: "cfToken-2")

        let report = KeychainMigrator.migrate(from: legacy, to: modern)

        XCTAssertEqual(report, .init(migrated: 2))
        XCTAssertEqual(try modern.loadToken(forAccount: "cfToken-1"), "t1")
        XCTAssertEqual(try modern.loadToken(forAccount: "cfToken-2"), "t2")
        XCTAssertTrue(try legacy.listAccounts().isEmpty)
    }

    func test_isIdempotent() throws {
        let legacy = EphemeralKeychain()
        let modern = EphemeralKeychain()
        try legacy.save(token: "t1", forAccount: "cfToken-1")
        _ = KeychainMigrator.migrate(from: legacy, to: modern)
        let second = KeychainMigrator.migrate(from: legacy, to: modern)
        XCTAssertEqual(second, .init())
        XCTAssertEqual(try modern.loadToken(forAccount: "cfToken-1"), "t1")
    }

    func test_failedWrite_keepsSource() throws {
        let legacy = EphemeralKeychain()
        let modern = FlakyKeychain()
        modern.failSave = true
        try legacy.save(token: "t1", forAccount: "cfToken-1")

        let report = KeychainMigrator.migrate(from: legacy, to: modern)

        XCTAssertEqual(report, .init(failed: 1))
        XCTAssertEqual(try legacy.loadToken(forAccount: "cfToken-1"), "t1", "Token must never be lost")
    }

    func test_readBackMismatch_keepsSource() throws {
        let legacy = EphemeralKeychain()
        let modern = FlakyKeychain()
        modern.corruptReadBack = true
        try legacy.save(token: "t1", forAccount: "cfToken-1")

        let report = KeychainMigrator.migrate(from: legacy, to: modern)

        XCTAssertEqual(report.failed, 1)
        XCTAssertEqual(try legacy.loadToken(forAccount: "cfToken-1"), "t1")
    }

    func test_destinationWins_whenAlreadyPresent() throws {
        let legacy = EphemeralKeychain()
        let modern = EphemeralKeychain()
        try legacy.save(token: "old", forAccount: "cfToken-1")
        try modern.save(token: "new", forAccount: "cfToken-1")

        let report = KeychainMigrator.migrate(from: legacy, to: modern)

        XCTAssertEqual(report, .init(alreadyPresent: 1))
        XCTAssertEqual(try modern.loadToken(forAccount: "cfToken-1"), "new")
        XCTAssertNil(try legacy.loadToken(forAccount: "cfToken-1"))
    }

    func test_failedSourceDelete_isRetriedNextTime() throws {
        let legacy = FlakyKeychain()
        let modern = EphemeralKeychain()
        try legacy.save(token: "t1", forAccount: "cfToken-1")
        legacy.failDelete = true

        XCTAssertEqual(KeychainMigrator.migrate(from: legacy, to: modern).failed, 1)
        XCTAssertEqual(try modern.loadToken(forAccount: "cfToken-1"), "t1")

        legacy.failDelete = false
        XCTAssertEqual(KeychainMigrator.migrate(from: legacy, to: modern), .init(alreadyPresent: 1))
        XCTAssertTrue(try legacy.listAccounts().isEmpty)
    }
}

#if os(macOS)
/// Exercises the real macOS keychains. Opt-in because it writes to the login
/// keychain of the machine running the tests:
///     FLAREPURGE_REAL_KEYCHAIN_TEST=1 swift test --filter RealKeychainMigrationTests
/// The data protection keychain needs a keychain-access-groups entitlement;
/// an unsigned `swift test` runner gets -34018, in which case only the
/// "token is never lost" half can be checked.
final class RealKeychainMigrationTests: XCTestCase {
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

    func test_legacyTokenSurvivesMigrationAttempt() throws {
        let legacy = KeychainManager(options: .init(service: service, useDataProtectionKeychain: false))
        try legacy.save(token: "legacy-token", forAccount: "cfToken-A")

        let manager = KeychainManager(options: .init(service: service, legacyFallback: true))
        let report = manager.migrateLegacyItems()

        // Whatever happened, the token must still be readable through the manager.
        XCTAssertEqual(try manager.loadToken(forAccount: "cfToken-A"), "legacy-token")

        let dataProtectionAvailable = report.migrated == 1
        if dataProtectionAvailable {
            XCTAssertNil(try legacy.loadToken(forAccount: "cfToken-A"), "Legacy copy must be deleted after migrating")
        } else {
            XCTAssertEqual(report.failed, 1)
            XCTAssertEqual(try legacy.loadToken(forAccount: "cfToken-A"), "legacy-token", "Failed migration keeps the legacy copy")
            throw XCTSkip("Data protection keychain unavailable to this runner (no entitlement); fallback path verified.")
        }
    }
}
#endif
