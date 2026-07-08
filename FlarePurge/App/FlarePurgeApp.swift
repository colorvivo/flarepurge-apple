import SwiftUI
#if canImport(AppKit)
import AppKit
#endif

@main
struct FlarePurgeApp: App {
    @State private var appState = AppState()
    @State private var showSettings = false

    @AppStorage("flarepurge.colorScheme", store: UserDefaults(suiteName: Constants.Storage.preferencesSuiteName))
    private var colorSchemeRaw: String = "system"

    #if os(macOS)
    // Wire an NSApplicationDelegate so we can set NSApp.appearance during
    // applicationWillFinishLaunching — that runs BEFORE any window is
    // created, which SwiftUI's .preferredColorScheme cannot guarantee on
    // Mac (AppKit chrome/title bars sometimes stay glued to the system
    // theme otherwise).
    @NSApplicationDelegateAdaptor(FlarePurgeAppDelegate.self) private var appDelegate
    #endif

    var body: some Scene {
        #if os(macOS)
        WindowGroup {
            ContentView()
                .environment(appState)
                .environment(\.openSettingsAction, { showSettings = true })
                .tint(Color("CloudflareOrange"))
                .adaptiveLayout()
                .preferredColorScheme(resolvedColorScheme)
                .frame(minWidth: 520, maxWidth: .infinity, minHeight: 480, maxHeight: .infinity)
                .sheet(isPresented: $showSettings) {
                    PreferencesView()
                        .environment(appState)
                        .tint(Color("CloudflareOrange"))
                        .preferredColorScheme(resolvedColorScheme)
                }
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
            // Replace the default "Settings…" item with a Button that drives
            // the modal sheet. Using a plain Button (not a SettingsLink)
            // avoids the duplicate-menu-entry glitch SwiftUI produces when a
            // `Settings { }` scene is also declared.
            CommandGroup(replacing: .appSettings) {
                Button {
                    showSettings = true
                } label: {
                    Text("settings.title", bundle: .main)
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }

        // The About window. SwiftUI Window (singleton, not WindowGroup)
        // only materialises when openWindow(id:) is called, so it doesn't
        // affect launch.
        Window(Text("about.menuTitle", bundle: .main), id: "flarepurge-about") {
            CustomAboutView()
                .preferredColorScheme(resolvedColorScheme)
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 520, height: 640)
        #else
        WindowGroup {
            ContentView()
                .environment(appState)
                .tint(Color("CloudflareOrange"))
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
