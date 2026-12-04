import XCTest
@testable import CloudflareKit

final class PinningKillSwitchTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private let url = URL(string: "https://flarepurge.com/status.json")!

    override func setUp() {
        super.setUp()
        suiteName = "PinningKillSwitchTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        MockURLProtocol.reset()
        super.tearDown()
    }

    /// Mutable clock shared with the kill switch under test.
    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var value: Date
        init(_ value: Date) { self.value = value }
        var now: Date {
            get { lock.lock(); defer { lock.unlock() }; return value }
            set { lock.lock(); value = newValue; lock.unlock() }
        }
    }

    private func makeSwitch(
        clock: Clock = Clock(Date()),
        status: Int = 200,
        body: String
    ) -> PinningKillSwitch {
        let url = self.url
        return PinningKillSwitch(defaults: defaults, now: { clock.now }, fetcher: { _ in
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
            return (Data(body.utf8), response)
        })
    }

    private func makeFailingSwitch(clock: Clock = Clock(Date())) -> PinningKillSwitch {
        PinningKillSwitch(defaults: defaults, now: { clock.now }, fetcher: { _ in
            throw URLError(.notConnectedToInternet)
        })
    }

    func test_default_isEnabled() {
        XCTAssertTrue(makeFailingSwitch().pinningEnabled)
    }

    func test_explicitFalse_disablesPinning() async {
        let killSwitch = makeSwitch(body: #"{"cert_pinning_enabled": false}"#)
        await killSwitch.refresh()
        XCTAssertFalse(killSwitch.pinningEnabled)
    }

    func test_explicitTrue_reenablesPinning() async {
        let clock = Clock(Date())
        await makeSwitch(clock: clock, body: #"{"cert_pinning_enabled": false}"#).refresh()
        let killSwitch = makeSwitch(clock: clock, body: #"{"cert_pinning_enabled": true}"#)
        await killSwitch.refresh()
        XCTAssertTrue(killSwitch.pinningEnabled)
    }

    func test_missingKey_meansEnabled() async {
        let clock = Clock(Date())
        await makeSwitch(clock: clock, body: #"{"cert_pinning_enabled": false}"#).refresh()
        let killSwitch = makeSwitch(clock: clock, body: #"{"status": "ok"}"#)
        await killSwitch.refresh()
        XCTAssertTrue(killSwitch.pinningEnabled, "A response without the key must turn pinning back ON")
    }

    func test_false_expiresAfterTTL_withoutReconfirmation() async {
        let clock = Clock(Date(timeIntervalSince1970: 1_800_000_000))
        let killSwitch = makeSwitch(clock: clock, body: #"{"cert_pinning_enabled": false}"#)
        await killSwitch.refresh()
        XCTAssertFalse(killSwitch.pinningEnabled)

        clock.now = clock.now.addingTimeInterval(PinningKillSwitch.disableTTL - 60)
        XCTAssertFalse(killSwitch.pinningEnabled, "Still within the TTL")

        clock.now = clock.now.addingTimeInterval(120)
        XCTAssertTrue(killSwitch.pinningEnabled, "An unconfirmed false must expire after 7 days")
    }

    func test_false_reconfirmationRenewsTTL() async {
        let clock = Clock(Date(timeIntervalSince1970: 1_800_000_000))
        let killSwitch = makeSwitch(clock: clock, body: #"{"cert_pinning_enabled": false}"#)
        await killSwitch.refresh()
        clock.now = clock.now.addingTimeInterval(PinningKillSwitch.disableTTL - 60)
        await killSwitch.refresh()
        clock.now = clock.now.addingTimeInterval(120)
        XCTAssertFalse(killSwitch.pinningEnabled, "Reconfirmed false restarts the 7-day window")
    }

    func test_networkFailure_keepsCachedValue_butExpiryStillApplies() async {
        let clock = Clock(Date(timeIntervalSince1970: 1_800_000_000))
        await makeSwitch(clock: clock, body: #"{"cert_pinning_enabled": false}"#).refresh()
        let failing = makeFailingSwitch(clock: clock)
        await failing.refresh()
        XCTAssertFalse(failing.pinningEnabled, "Network error keeps the cached false")
        clock.now = clock.now.addingTimeInterval(PinningKillSwitch.disableTTL + 1)
        await failing.refresh()
        XCTAssertTrue(failing.pinningEnabled, "Network errors cannot extend a false past its TTL")
    }

    func test_httpError_keepsCachedValue() async {
        let clock = Clock(Date())
        await makeSwitch(clock: clock, body: #"{"cert_pinning_enabled": false}"#).refresh()
        let killSwitch = makeSwitch(clock: clock, status: 503, body: #"{"cert_pinning_enabled": true}"#)
        await killSwitch.refresh()
        XCTAssertFalse(killSwitch.pinningEnabled)
    }

    func test_malformedJSON_keepsCachedValue() async {
        let killSwitch = makeSwitch(body: "not json")
        await killSwitch.refresh()
        XCTAssertTrue(killSwitch.pinningEnabled)
    }

    func test_legacyFalseWithoutDate_isTreatedAsExpired() {
        defaults.set(false, forKey: PinningKillSwitch.enabledKey)
        XCTAssertTrue(makeFailingSwitch().pinningEnabled)
    }

    func test_disabledDateInTheFuture_isNotTrusted() {
        let clock = Clock(Date(timeIntervalSince1970: 1_800_000_000))
        defaults.set(false, forKey: PinningKillSwitch.enabledKey)
        defaults.set(clock.now.addingTimeInterval(3600), forKey: PinningKillSwitch.disabledAtKey)
        XCTAssertTrue(makeFailingSwitch(clock: clock).pinningEnabled)
    }

    func test_oversizedBody_isIgnored() async {
        let padding = String(repeating: " ", count: PinningKillSwitch.maxBodyBytes)
        let killSwitch = makeSwitch(body: #"{"cert_pinning_enabled": false}"# + padding)
        await killSwitch.refresh()
        XCTAssertTrue(killSwitch.pinningEnabled)
    }

    func test_defaultFetcher_rejectsOversizedStream() async {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        MockURLProtocol.handler = { _ in
            .json(Data(repeating: 0x20, count: 4096))
        }
        let fetcher = PinningKillSwitch.makeDefaultFetcher(configuration: config, maxBytes: 1024)
        do {
            _ = try await fetcher(url)
            XCTFail("Expected bodyTooLarge")
        } catch PinningKillSwitch.FetchError.bodyTooLarge {
            // expected
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func test_defaultFetcher_returnsSmallBody() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        MockURLProtocol.handler = { request in
            XCTAssertTrue(request.value(forHTTPHeaderField: "User-Agent")?.hasPrefix("FlarePurge/") ?? false)
            return .json(Data(#"{"cert_pinning_enabled": true}"#.utf8))
        }
        let fetcher = PinningKillSwitch.makeDefaultFetcher(configuration: config, maxBytes: 1024)
        let (data, response) = try await fetcher(url)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), #"{"cert_pinning_enabled": true}"#)
    }
}
