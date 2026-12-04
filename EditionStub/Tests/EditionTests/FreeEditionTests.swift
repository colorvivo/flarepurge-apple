import XCTest
import EditionKit
@testable import Edition

@MainActor
final class FreeEditionTests: XCTestCase {
    func testTheFreeEditionIsFreeAndAddsNothing() {
        let edition = EditionFactory.make()
        XCTAssertEqual(edition.kind, .free)
        XCTAssertEqual(edition.entitlement, .notApplicable)
        for slot in Slot.allCases {
            XCTAssertTrue(edition.contributions(for: slot).isEmpty, "\(slot)")
        }
        // Not even for a zone: the free edition has no extra purge modes.
        let zone = ZoneReference(id: "z1", name: "example.com", accountID: "a1", planName: "Free Website")
        for slot in Slot.allCases {
            XCTAssertTrue(edition.contributions(for: slot, context: SlotContext(zone: zone)).isEmpty, "\(slot)")
        }
        XCTAssertTrue(edition.extraTokenPermissions().isEmpty)
        XCTAssertFalse(edition.aboutPriceLabel().isEmpty)
        XCTAssertFalse(edition.handle(url: URL(string: "flarepurge://anything")!))
        XCTAssertNil(edition.purgeSourceLabel("widget"))
    }
}
