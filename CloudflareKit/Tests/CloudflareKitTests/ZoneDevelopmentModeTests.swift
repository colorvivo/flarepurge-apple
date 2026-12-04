import XCTest
@testable import CloudflareKit

final class ZoneDevelopmentModeTests: XCTestCase {
    private func zone(json developmentMode: String?) throws -> Zone {
        let field = developmentMode.map { #","development_mode":\#($0)"# } ?? ""
        let json = #"{"id":"z1","name":"example.com","status":"active"\#(field)}"#
        return try JSONDecoder().decode(Zone.self, from: Data(json.utf8))
    }

    func testPositiveSecondsMeanItIsOnUntilThen() throws {
        let before = Date()
        let decoded = try zone(json: "7200")
        let end = try XCTUnwrap(decoded.developmentModeEndsAt)
        XCTAssertEqual(end.timeIntervalSince(before), 7200, accuracy: 2)
        XCTAssertTrue(decoded.isInDevelopmentMode())
        XCTAssertEqual(try XCTUnwrap(decoded.developmentModeRemaining()), 7200, accuracy: 2)
        XCTAssertFalse(decoded.isInDevelopmentMode(now: end.addingTimeInterval(1)), "It turns itself off")
        XCTAssertNil(decoded.developmentModeRemaining(now: end))
    }

    func testZeroNegativeAbsentAndNullMeanOff() throws {
        for value in ["0", "-3600", "null", nil] as [String?] {
            let decoded = try zone(json: value)
            XCTAssertNil(decoded.developmentModeEndsAt, "development_mode = \(value ?? "absent")")
            XCTAssertFalse(decoded.isInDevelopmentMode())
        }
    }

    func testAnUnexpectedTypeDoesNotBreakTheZone() throws {
        let decoded = try zone(json: #""on""#)
        XCTAssertNil(decoded.developmentModeEndsAt)
        XCTAssertEqual(decoded.name, "example.com")
    }

    func testTheEndSurvivesTheZoneCacheWithoutRestarting() throws {
        let end = Date(timeIntervalSince1970: 2_000_000_000)
        let original = Zone(id: "z1", name: "example.com", status: "active", developmentModeEndsAt: end)
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Zone.self, from: data)
        XCTAssertEqual(decoded.developmentModeEndsAt, end)
        XCTAssertEqual(decoded, original)
    }

    func testEndIsWholeSecondsSoRefetchesCompareEqual() {
        let now = Date(timeIntervalSince1970: 1_000.4)
        XCTAssertEqual(Zone.developmentModeEnd(seconds: 60, now: now), Date(timeIntervalSince1970: 1_060))
        XCTAssertNil(Zone.developmentModeEnd(seconds: .infinity, now: now))
    }
}
