import SwiftUI
import EditionKit
#if canImport(AppKit)
import AppKit
#endif

@main
struct FlarePurgeApp: App {
    @State private var appState = AppState()

    @AppStorage("flarepurge.colorScheme", store: UserDefaults(suiteName: Constants.Storage.preferencesSuiteName))
    private var colorSchemeRaw: String = "system"

    #if os(macOS)
    @AppStorage(MenuBarExtraContent<EmptyView>.defaultsKey,
                store: UserDefaults(suiteName: Constants.Storage.preferencesSuiteName))
    private var menuBarExtraEnabled: Bool = false

    // Wire an NSApplicationDelegate so we can set NSApp.appearance during
    // applicationWillFinishLaunching — that runs BEFORE any window is
    // created, which SwiftUI's .preferredColorScheme cannot guarantee on
    // Mac (AppKit chrome/title bars sometimes stay glued to the system
    // theme otherwise).
    @NSApplicationDelegateAdaptor(FlarePurgeAppDelegate.self) private var appDelegate
    #endif

    var body: some Scene {
        #if os(macOS)
        WindowGroup(id: MainWindow.id) {
            ContentView()
                .environment(appState)
                .modifier(SettingsOpener())
                .tint(FPColor.accentText)
                .adaptiveLayout()
                .preferredColorScheme(resolvedColorScheme)
                .frame(minWidth: 520, maxWidth: .infinity, minHeight: 480, maxHeight: .infinity)
        }
        .defaultSize(width: 960, height: 680)
        .windowResizability(.contentMinSize)
        .commands {
            // Replace the native "About FlarePurge" menu item so it opens
            // our bespoke window (bigger icon, more breathing room) instead
            // of NSApp.orderFrontStandardAboutPanel, which caps the icon at
            // ~128pt and wraps credits in a narrow text field.
            CommandGroup(replacing: .appInfo) {
                AboutMenuItem()
            }
            PurgeCommands(appState: appState)
        }

        // A real Settings window (U-14): ⌘, opens it, it stays open next
        // to the main window, and it doesn't block the app like the sheet did.
        Settings {
            PreferencesView()
                .environment(appState)
                .tint(FPColor.accentText)
                .preferredColorScheme(resolvedColorScheme)
        }

        // Purge history window (⌘Y in the Purge menu).
        Window(Text("history.title", bundle: .main), id: HistoryWindow.id) {
            NavigationStack {
                PurgeHistoryView()
            }
            .environment(appState)
            .tint(FPColor.accentText)
            .preferredColorScheme(resolvedColorScheme)
            .frame(minWidth: 420, minHeight: 360)
        }
        .defaultSize(width: 520, height: 600)

        // Free menu bar extra, off by default (Settings › General).
        MenuBarExtra(isInserted: $menuBarExtraEnabled) {
            MenuBarExtraContent {
                // Extension point of the linked edition (empty in the free one).
                ContributionList(appState.edition.contributions(for: .menuBarSections))
            }
            .environment(appState)
        } label: {
            Image(systemName: "flame.fill")
                .accessibilityLabel(Text("app.name", bundle: .main))
        }
        .menuBarExtraStyle(.menu)

        // The About window. SwiftUI Window (singleton, not WindowGroup)
        // only materialises when openWindow(id:) is called, so it doesn't
        // affect launch.
        Window(Text("about.menuTitle", bundle: .main), id: "flarepurge-about") {
            CustomAboutView(priceLabel: appState.edition.aboutPriceLabel())
                .preferredColorScheme(resolvedColorScheme)
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 520, height: 640)
        #else
        WindowGroup {
            ContentView()
                .environment(appState)
                .tint(FPColor.accentText)
                .adaptiveLayout()
                .preferredColorScheme(resolvedColorScheme)
        }
        #endif
    }

    private var resolvedColorScheme: ColorScheme? {
        // Screenshot runs override the picker — this ensures the captured
        // light/dark matches what the driver script requested regardless of
        // whatever value the user may have persisted in AppStorage.
        if let forced = DemoMode.forcedAppearance { return forced }
        switch colorSchemeRaw {
        case "light": return .light
        case "dark": return .dark
        default: return nil   // "system" or any unknown value → follow system
        }
    }
}

#if os(macOS)
/// Stamps the NSApp appearance + erases any persisted colorScheme pick
/// when the screenshot driver launches us with -FPDemoAppearance. Runs
/// before SwiftUI creates the first window.
final class FlarePurgeAppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        guard let forced = DemoMode.forcedAppearance else { return }
        let named: NSAppearance.Name = forced == .dark ? .darkAqua : .aqua
        NSApp.appearance = NSAppearance(named: named)
        // Clear any stored user preference so the @AppStorage-driven
        // resolvedColorScheme resolves via DemoMode.forcedAppearance
        // rather than whatever the host Mac user picked last time.
        UserDefaults(suiteName: Constants.Storage.preferencesSuiteName)?
            .removeObject(forKey: "flarepurge.colorScheme")
    }
}

/// Bridges SwiftUI's `openSettings` (macOS 14) to the app's
/// `openSettingsAction`, which the sidebar and other views call.
private struct SettingsOpener: ViewModifier {
    @Environment(\.openSettings) private var openSettings

    func body(content: Content) -> some View {
        content.environment(\.openSettingsAction, { openSettings() })
    }
}

/// Extracted so it can read `@Environment(\.openWindow)` — the App body
/// itself can't host that environment value because it isn't a View.
private struct AboutMenuItem: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button {
            openWindow(id: "flarepurge-about")
        } label: {
            Text("about.menuTitle", bundle: .main)
        }
    }
}
#endif
