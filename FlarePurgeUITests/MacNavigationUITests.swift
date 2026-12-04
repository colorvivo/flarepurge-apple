import XCTest

#if os(macOS)
/// Mac window navigation: the zones table and the sidebar (mac UI fixes,
/// December 2026). Demo mode, English.
final class MacNavigationUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-FPDemoMode", "1", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        app.activate()
    }

    override func tearDownWithError() throws {
        app.terminate()
    }

    /// A click on the zone NAME (not beside it) selects the row and opens the
    /// zone in the inspector, also when the window is already active.
    func test_clickOnZoneNameSelectsTheRow() throws {
        let table = zonesTable
        XCTAssertTrue(table.waitForExistence(timeout: 10))
        // The window is already key after launch, so neither click is the one
        // that activates it (a click that activates the window always
        // selected the row, even on the name).
        table.staticTexts["actualitecloud.com"].firstMatch.click()
        XCTAssertTrue(zoneIDLabel("cv06actualitecloud").waitForExistence(timeout: 5))

        table.staticTexts["cloudnews.tech"].firstMatch.click()
        XCTAssertTrue(zoneIDLabel("cv05cloudnewstech").waitForExistence(timeout: 5),
                      "The inspector should show the zone whose name was clicked")
    }

    /// ⌘-click on the selected "Zones" row used to deselect it, and the
    /// inspector stayed blank whatever zone was picked next.
    func test_zonesSectionCannotBeDeselected() throws {
        let table = zonesTable
        XCTAssertTrue(table.waitForExistence(timeout: 10))

        let zonesRow = app.outlines["Sidebar"].buttons["Zones"].firstMatch
        XCTAssertTrue(zonesRow.waitForExistence(timeout: 5))
        zonesRow.click()
        XCUIElement.perform(withKeyModifiers: .command) { zonesRow.click() }

        XCTAssertTrue(text("Select a zone to see details").waitForExistence(timeout: 5),
                      "With no zone picked, the inspector should show its placeholder")

        table.staticTexts["colorvivo.com"].firstMatch.click()
        XCTAssertTrue(zoneIDLabel("cv01colorvivocom").waitForExistence(timeout: 5),
                      "The inspector should show the picked zone")
    }

    /// SwiftUI's `Table` reaches the accessibility tree as an outline, next to
    /// the sidebar's.
    private var zonesTable: XCUIElement {
        app.outlines.matching(NSPredicate(format: "label != %@", "Sidebar")).firstMatch
    }

    private func text(_ fragment: String) -> XCUIElement {
        app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS[c] %@ OR value CONTAINS[c] %@", fragment, fragment)
        ).firstMatch
    }

    /// The inspector shows "Zone ID · <id>" for the zone it displays (a
    /// combined `MonoTag` element, not a static text).
    private func zoneIDLabel(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS[c] %@", "· \(id)")
        ).firstMatch
    }
}

/// The floating "Purge N favorites" button of the compact layout opens the
/// same confirmation as the other "purge all favorites" entry points; it used
/// to purge on the click. Return must not confirm (destructive): only ⌘⌫ or
/// the button do. A Mac window never resolves to the compact layout by
/// itself, so demo mode forces it with `-FPDemoLayout compact`.
final class MacCompactFavoritesUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-FPDemoMode", "1", "-FPDemoLayout", "compact",
                                "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        app.activate()
    }

    override func tearDownWithError() throws {
        app.terminate()
    }

    func test_favoritesButtonAsksForConfirmation_andReturnDoesNotPurge() throws {
        let fab = app.buttons["favoritesFAB"].firstMatch
        XCTAssertTrue(fab.waitForExistence(timeout: 10), "The compact layout should show the favorites button")
        fab.click()

        let confirm = app.buttons["accountPurgeConfirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "A click must open the confirmation, not purge")
        // Demo mode seeds 3 favorites; the sheet purges all of them.
        XCTAssertTrue(app.staticTexts["Purge 3 zones"].firstMatch.exists || confirm.label.contains("3"),
                      "The confirmation should count every favorite")

        app.typeKey(.return, modifierFlags: [])
        XCTAssertFalse(app.progressIndicators.firstMatch.waitForExistence(timeout: 2),
                       "Return must not start the purge")
        XCTAssertTrue(confirm.exists, "Return must not confirm a destructive purge")

        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5), "Esc should cancel")
        XCTAssertTrue(fab.exists, "Cancelling leaves the list as it was")

        // The Cancel button cancels too.
        fab.click()
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        app.buttons["accountPurgeCancel"].firstMatch.click()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
    }
}
#endif
