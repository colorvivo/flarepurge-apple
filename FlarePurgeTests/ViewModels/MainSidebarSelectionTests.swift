import XCTest
@testable import FlarePurge
import CloudflareKit

/// The sidebar can never be left without a section, and the zones section
/// always has something in its inspector column (mac UI fixes, December 2026:
/// ⌘-click on the selected "Zones" row deselected it and the inspector stayed
/// blank whatever zone was picked).
final class MainSidebarSelectionTests: XCTestCase {
    private typealias Item = MainSidebarView.SidebarItem
    private typealias Inspector = MainSidebarView.InspectorContent

    private let zone = Zone(id: "z1", name: "example.com", status: "active")

    func test_deselectionKeepsTheCurrentSection() {
        XCTAssertEqual(Item.resolve(current: .zones, proposed: nil), .zones)
        XCTAssertEqual(Item.resolve(current: .history, proposed: nil), .history)
    }

    func test_aNewSectionIsTaken() {
        XCTAssertEqual(Item.resolve(current: .zones, proposed: .history), .history)
        XCTAssertEqual(Item.resolve(current: .history, proposed: .zones), .zones)
        XCTAssertEqual(Item.resolve(current: .zones, proposed: .zones), .zones)
    }

    func test_zonesSectionShowsThePickedZone() {
        XCTAssertEqual(Inspector.make(section: .zones, selectedZone: zone), .zone(zone))
    }

    func test_zonesSectionWithoutAZoneShowsThePlaceholder() {
        XCTAssertEqual(Inspector.make(section: .zones, selectedZone: nil), .placeholder)
    }

    func test_otherSectionsHaveNoInspector() {
        XCTAssertEqual(Inspector.make(section: .history, selectedZone: zone), .none)
        XCTAssertEqual(Inspector.make(section: .settings, selectedZone: nil), .none)
    }
}
