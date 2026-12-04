import XCTest
import SwiftUI
@testable import EditionKit

final class EditionKitTests: XCTestCase {
    func testOnlyTrialActiveAndGraceGrantAccess() {
        let date = Date(timeIntervalSince1970: 0)
        let granting: [Entitlement] = [.trial(until: date), .active(renewsAt: nil), .active(renewsAt: date), .grace(until: date)]
        let denying: [Entitlement] = [.notApplicable, .unknown, .billingRetry, .expired, .revoked]
        XCTAssertTrue(granting.allSatisfy(\.grantsAccess))
        XCTAssertFalse(denying.contains(where: \.grantsAccess))
    }

    func testTokenPermissionIsIdentifiedByItsScopePath() {
        let permission = TokenPermission(name: "Zone · Read", scopePath: "Zone → Zone → Read", purpose: "List zones")
        XCTAssertEqual(permission.id, "Zone → Zone → Read")
    }

    @MainActor
    func testContributionKeepsItsID() {
        let contribution = Contribution(id: "example") { Text(verbatim: "x") }
        XCTAssertEqual(contribution.id, "example")
    }

    func testSlotsAreTheOnesTheAppHosts() {
        XCTAssertEqual(Set(Slot.allCases.map(\.rawValue)), ["settingsSections", "menuBarSections", "purgeModes", "zoneInsights", "appDestinations"])
    }

    @MainActor
    func testAContributionWithALauncherIsNotShownInline() {
        let launcher = Contribution.Launcher(title: "T", subtitle: "S", actionLabel: "Open", systemImage: "star")
        let inline = Contribution(id: "inline") { Text(verbatim: "x") }
        let launched = Contribution(id: "launched", launcher: launcher) { Text(verbatim: "y") }
        XCTAssertNil(inline.launcher)
        XCTAssertNotNil(launched.launcher)
        XCTAssertEqual(launched.launcher?.systemImage, "star")
    }

    func testSlotContextDefaultsToNoZone() {
        XCTAssertNil(SlotContext.none.zone)
        let zone = ZoneReference(id: "z1", name: "example.com", accountID: "a1", planName: "Free Website")
        XCTAssertEqual(SlotContext(zone: zone).zone, zone)
    }

    func testZoneEndpointNamesAreOneLowercaseSegment() {
        XCTAssertTrue(ZoneEndpointName.isValid("purge_cache"))
        XCTAssertTrue(ZoneEndpointName.isValid("some_endpoint"))
        for bad in ["", "Purge", "a/b", "../x", "x?y=1", "dns_records/1", "purge-cache", "caché", String(repeating: "a", count: 65)] {
            XCTAssertFalse(ZoneEndpointName.isValid(bad), bad)
        }
    }

    func testZonePathsAreEmptyOrFewValidSegments() {
        for good in ["", "some_resource", "group/some_setting", "a/b/c/d"] {
            XCTAssertTrue(ZoneEndpointName.isValidPath(good), good)
        }
        for bad in ["/", "/a", "a/", "a//b", "a/b/c/d/e", "../a", "a/B", "a/1", "a?b=1", "a/b#c", "a b"] {
            XCTAssertFalse(ZoneEndpointName.isValidPath(bad), bad)
        }
    }

    func testPurgeRecordKeepsItsValues() {
        let date = Date(timeIntervalSince1970: 100)
        let record = PurgeRecord(date: date, summary: "Everything", succeeded: false)
        XCTAssertEqual(record.date, date)
        XCTAssertEqual(record.summary, "Everything")
        XCTAssertFalse(record.succeeded)
    }
}
