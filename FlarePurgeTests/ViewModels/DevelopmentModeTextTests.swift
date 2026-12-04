import XCTest
import CloudflareKit
@testable import FlarePurge

final class DevelopmentModeTextTests: XCTestCase {
    func testRemainingIsHoursAndMinutesRoundedUp() {
        let text = DevelopmentModeText.remaining(2 * 3600 + 9 * 60 + 30)
        XCTAssertTrue(text.contains("2"), text)
        XCTAssertTrue(text.contains("10"), "2 h 9 min 30 s reads as 2 h 10 min: \(text)")
        XCTAssertTrue(DevelopmentModeText.remaining(10).contains("1"), "The last minute is never 0")
        XCTAssertFalse(DevelopmentModeText.remaining(10).contains("0"))
    }

    func testTitleAndAccessibilityTextCarryTheTimeLeft() {
        let remaining = DevelopmentModeText.remaining(600)
        XCTAssertTrue(DevelopmentModeText.title(remaining: 600).contains(remaining))
        XCTAssertTrue(DevelopmentModeText.accessibilityLabel(remaining: 600).contains(remaining))
    }

    func testRemainingIsGoneOnceItEnds() {
        let now = Date(timeIntervalSince1970: 1_000)
        let zone = Zone(id: "z", name: "example.com", status: "active",
                        developmentModeEndsAt: now.addingTimeInterval(60))
        XCTAssertNotNil(zone.developmentModeRemaining(now: now))
        XCTAssertNil(zone.developmentModeRemaining(now: now.addingTimeInterval(60)))
        XCTAssertFalse(Zone(id: "z", name: "example.com", status: "active").isInDevelopmentMode(now: now))
    }
}
