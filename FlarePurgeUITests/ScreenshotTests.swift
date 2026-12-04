import XCTest

/// App Store screenshot generator. Runs through the main screens with
/// demo fixtures (launched via `-FPDemoMode 1`) and attaches a screenshot
/// to the result bundle for each key state. The driver script
/// `scripts/make-screenshots.sh` extracts the attachments and renames
/// them into `screenshots/{device}/{lang}/NN-name.png`.
///
/// Language is driven by `-AppleLanguages` + `-AppleLocale` launch args
/// injected by the driver script (NOT inside the test).
final class ScreenshotTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testCaptureAllScreens() throws {
        let app = XCUIApplication()
        // Demo mode seeds fixture account + zones + favorites.
        // Any extra language/locale args come from the driver script.
        app.launchArguments += ["-FPDemoMode", "1"]
        // Driver script exports FP_APPEARANCE=light|dark when it wants a
        // specific color scheme for the run (App Store accepts both). If
        // unset the app follows the simulator's system appearance.
        if let appearance = ProcessInfo.processInfo.environment["FP_APPEARANCE"],
           appearance == "light" || appearance == "dark" {
            app.launchArguments += ["-FPDemoAppearance", appearance]
        }
        app.launch()

        // Give the UI a moment to settle into the "authenticated" state.
        sleep(2)

        // 1 — Zones list (default landing screen).
        capture(app, name: "01-zones")

        // 2 — Zone detail: tap the first zone.
        if tapFirstZone(app) {
            sleep(1)
            capture(app, name: "02-zone-detail")

            // 3 — Purge confirmation modal. The primary CTA at the bottom
            // opens a confirm sheet ("Purge <zone>?"). Capture that sheet,
            // then cancel so the flow can continue to selective purge.
            if tapPurgeEverything(app) {
                sleep(1)
                capture(app, name: "03-purge-confirm")
                dismissSheet(app)
                sleep(1)
            }

            // 4 — Selective purge sheet.
            if tapSelective(app) {
                sleep(1)
                capture(app, name: "04-selective-purge")
                dismissSheet(app)
            }

            goBack(app)
        }

        // 5 — Account switcher (iOS only — pill top-right).
        #if os(iOS)
        if tapAccountPill(app) {
            sleep(1)
            capture(app, name: "05-account-switcher")
            dismissSheet(app)
        }
        #endif

        // 6 — Settings tab.
        if openSettings(app) {
            sleep(1)
            capture(app, name: "06-settings")

            // 7 — About detail (iOS: inset-grouped list cell inside Settings.
            // Mac: dismiss settings sheet, then fire the app-menu item that
            // opens our custom About window).
            #if os(iOS)
            if tapAbout(app) {
                sleep(1)
                capture(app, name: "07-about")
            }
            #else
            app.typeKey("w", modifierFlags: .command)   // closes the Settings window
            sleep(1)
            if openMacAbout(app) {
                sleep(1)
                capture(app, name: "07-about")
            }
            #endif
        }
    }

    private func tapPurgeEverything(_ app: XCUIApplication) -> Bool {
        // The CTA has a composed a11y label: "Purge all cache for <zone>..."
        // (EN) / "Purgar toda la cache de <zone>..." (ES). Match by prefix.
        let prefixes: [String] = [
            "Purge all cache", "Purgar toda la cache",
            "Purge everything", "Purgar todo"
        ]
        for prefix in prefixes {
            let btn = app.buttons.matching(
                NSPredicate(format: "label BEGINSWITH[c] %@", prefix)
            ).firstMatch
            if btn.waitForExistence(timeout: 2) { press(btn); return true }
        }
        return false
    }

    // MARK: - Navigation helpers

    /// On macOS `tap()` compiles but does not press SwiftUI card buttons;
    /// `click()` does.
    private func press(_ element: XCUIElement) {
        #if os(macOS)
        element.click()
        #else
        element.tap()
        #endif
    }

    private func capture(_ app: XCUIApplication, name: String) {
        #if os(macOS)
        // Crop to the main app window. `app.screenshot()` on Mac captures
        // the entire display including other apps; the Window element
        // returns just our app surface (sheets render over it so they are
        // still included in the image).
        // The main window, by its scene identifier ("main-AppWindow-1"): the
        // Settings and About windows open in front of it and would otherwise
        // be the first match. Windows over it still show in its frame.
        let main = app.windows.matching(NSPredicate(format: "identifier BEGINSWITH %@", "main")).firstMatch
        let window = main.exists ? main : app.windows.firstMatch
        let screenshot: XCUIScreenshot = window.exists ? window.screenshot() : app.screenshot()
        #else
        let screenshot = app.screenshot()
        #endif
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func tapFirstZone(_ app: XCUIApplication) -> Bool {
        #if os(macOS)
        return clickFirstZoneInTable(app)
        #else
        // Try multiple selectors — iOS custom rows / iPad list.
        let candidates: [String] = [
            "colorvivo.com", "flarepurge.com", "agentready.md", "revistacloud.com"
        ]
        for name in candidates {
            // firstMatch: once a zone is open its name also shows in the
            // inspector, and a plain subscript would fail with "Multiple
            // matching elements".
            let hit = app.staticTexts[name].firstMatch
            if hit.waitForExistence(timeout: 3) {
                hit.tap()
                return true
            }
        }
        return false
        #endif
    }

    #if os(macOS)
    /// The Mac zone list is a SwiftUI `Table`, which reaches the
    /// accessibility tree as an outline next to the sidebar's. `tap()` on an
    /// app-wide static text did not select the row (the 1.8 Mac screenshots
    /// were taken by hand). Click the zone name inside the table, with the
    /// app active, and wait for the inspector to show the zone ("Zone ID ·
    /// <id>"); click once more if the first click only activated the window.
    private func clickFirstZoneInTable(_ app: XCUIApplication) -> Bool {
        app.activate()
        let table = app.outlines.matching(NSPredicate(format: "label != %@", "Sidebar")).firstMatch
        guard table.waitForExistence(timeout: 10) else { return false }
        let zones: [(name: String, id: String)] = [
            ("colorvivo.com", "cv01colorvivocom"), ("flarepurge.com", "cv02flarepurgecom")
        ]
        for zone in zones {
            let name = table.staticTexts[zone.name].firstMatch
            guard name.waitForExistence(timeout: 3) else { continue }
            let inspector = app.descendants(matching: .any).matching(
                NSPredicate(format: "label CONTAINS[c] %@", "· \(zone.id)")
            ).firstMatch
            for _ in 0..<2 {
                name.click()
                if inspector.waitForExistence(timeout: 3) { return true }
            }
        }
        return false
    }
    #endif

    private func tapSelective(_ app: XCUIApplication) -> Bool {
        // The Mac "selective" PurgeActionCard exposes its accessibility label
        // as the concatenation of the title + subtitle + trailing button text,
        // e.g. "Purge selective Purge specific URLs or hosts. Configure →".
        // iOS uses an IOSActionCard that shows similar composed labels. Match
        // by CONTAINS on the localized title fragments.
        let fragments: [String] = [
            "Selective purge", "Purge selective", "Purga selectiva",
            "Choose targets", "Elegir objetivos", "Configure"
        ]
        for fragment in fragments {
            let btn = app.buttons.matching(
                NSPredicate(format: "label CONTAINS[c] %@", fragment)
            ).firstMatch
            if btn.waitForExistence(timeout: 2) { press(btn); return true }
        }
        // Last-ditch fallback — any static text with the localized title.
        for fragment in fragments {
            let txt = app.staticTexts.matching(
                NSPredicate(format: "label CONTAINS[c] %@", fragment)
            ).firstMatch
            if txt.exists { press(txt); return true }
        }
        return false
    }

    #if os(iOS)
    private func tapAccountPill(_ app: XCUIApplication) -> Bool {
        let candidates = ["colorvivo", "Color Vivo"]
        for label in candidates {
            let pill = app.buttons[label]
            if pill.waitForExistence(timeout: 2) {
                pill.tap()
                return true
            }
        }
        return false
    }

    private func tapAbout(_ app: XCUIApplication) -> Bool {
        let candidates = ["About", "Acerca de"]
        for label in candidates {
            // Exact match button/cell first (iPhone inset-grouped List).
            let btn = app.buttons[label]
            if btn.waitForExistence(timeout: 2) { btn.tap(); return true }
            let cell = app.cells.containing(NSPredicate(format: "label CONTAINS[c] %@", label)).firstMatch
            if cell.waitForExistence(timeout: 1) { cell.tap(); return true }
            // iPad sidebar: the List row is a staticText with NavigationLink wrapper.
            let txt = app.staticTexts[label]
            if txt.waitForExistence(timeout: 1) { txt.tap(); return true }
        }
        return false
    }
    #endif

    private func openSettings(_ app: XCUIApplication) -> Bool {
        #if os(macOS)
        // Mac: ⌘, opens the SwiftUI Settings window over the main window.
        app.typeKey(",", modifierFlags: .command)
        return app.windows.matching(NSPredicate(format: "identifier CONTAINS %@", "Settings"))
            .firstMatch.waitForExistence(timeout: 5)
        #else
        // iPhone custom floating tab bar: "Settings" button in accessibility tree.
        // iPad sidebar: NavigationLink labeled "Settings" — reachable as cell or staticText.
        let candidates = ["Settings", "Ajustes", "Configuración"]
        for label in candidates {
            let btn = app.buttons[label]
            if btn.waitForExistence(timeout: 2) {
                btn.tap()
                return true
            }
            // iPad sidebar List row — try cell.
            let cell = app.cells.containing(NSPredicate(format: "label CONTAINS[c] %@", label)).firstMatch
            if cell.waitForExistence(timeout: 1) {
                cell.tap()
                return true
            }
            // Fallback: any staticText.
            let txt = app.staticTexts[label]
            if txt.waitForExistence(timeout: 1) {
                txt.tap()
                return true
            }
        }
        return false
        #endif
    }

    #if os(macOS)
    /// Triggers the bespoke "About FlarePurge" window via the app menu.
    /// We click the app menu first to open it (so the menu item becomes
    /// `hittable`), then click the About item. Using firstMatch because
    /// macOS exposes the menu items both under the menuBar and under the
    /// opened menu, and a raw subscript match is ambiguous.
    private func openMacAbout(_ app: XCUIApplication) -> Bool {
        let menuBar = app.menuBars.firstMatch
        // Open the application menu (always the second menu bar item;
        // the first is the Apple menu).
        let appMenu = menuBar.menuBarItems.element(boundBy: 1)
        if appMenu.waitForExistence(timeout: 2) { appMenu.click() } else { return false }

        let candidates = ["About FlarePurge", "Acerca de FlarePurge"]
        for label in candidates {
            let item = menuBar.menuItems.matching(
                NSPredicate(format: "title == %@ OR label == %@", label, label)
            ).firstMatch
            if item.waitForExistence(timeout: 2) { item.click(); return true }
        }
        return false
    }
    #endif

    private func dismissSheet(_ app: XCUIApplication) {
        #if os(macOS)
        // Every Mac sheet cancels with Esc (and "Cancel" can match several
        // buttons once a sheet is open over the window).
        app.typeKey(.escape, modifierFlags: [])
        return
        #else
        let cancel = app.buttons["Cancel"]
        if cancel.exists { cancel.tap(); return }
        let esc = app.buttons["Cancelar"]
        if esc.exists { esc.tap(); return }
        // Swipe down as fallback on iOS sheets.
        app.swipeDown(velocity: .fast)
        #endif
    }

    private func goBack(_ app: XCUIApplication) {
        #if os(iOS)
        let back = app.navigationBars.buttons.element(boundBy: 0)
        if back.exists { back.tap(); return }
        app.swipeRight()
        #endif
        // Mac: NavigationSplitView keeps the zone detail in the trailing
        // pane; there is no back navigation. No-op.
    }
}
