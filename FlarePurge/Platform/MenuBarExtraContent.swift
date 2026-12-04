#if os(macOS)
import SwiftUI
import AppKit
import CloudflareKit

/// Free, basic menu bar extra (off by default; Settings › General). A plain
/// `.menu`-style menu: purge a favorite (with confirmation), see the last
/// purge, open the app.
///
/// Extension point: `additionalSections` is inserted between the favorites
/// and the last purge, for future sections of this menu. It is empty today.
struct MenuBarExtraContent<AdditionalSections: View>: View {
    @Environment(AppState.self) private var appState
    @Environment(\.openWindow) private var openWindow
    private let additionalSections: AdditionalSections

    init(@ViewBuilder additionalSections: () -> AdditionalSections = { EmptyView() }) {
        self.additionalSections = additionalSections()
    }

    /// No dot in this key, on purpose. Bound through `@AppStorage` to
    /// `MenuBarExtra(isInserted:)`, a key with a dot ("flarepurge.menuBarExtra")
    /// sends SwiftUI into an endless main menu / menu bar extra update loop at
    /// launch on macOS 27.2: main thread at 100 % in
    /// `GraphHost.flushTransactions`, the app never answers a click. The same
    /// key without the dot, or a `@State` binding, does not loop. A 12-line app
    /// with only a `WindowGroup` and that `MenuBarExtra` reproduces it, so the
    /// loop is SwiftUI's; the key is the only part we control. Keep it dot-free
    /// if it is ever renamed.
    static var defaultsKey: String { "flarepurgeMenuBarExtra" }

    var body: some View {
        let favorites = appState.activeZoneList?.allFavorites ?? []

        // A purge from this menu that hit Cloudflare's rate limit waits and
        // resumes on its own; the menu says until when and can stop it.
        if let resumeAt = appState.purgeWaiter.resumeAt {
            Section {
                Text(String(format: String(localized: "menuBar.waiting",
                                           defaultValue: "Waiting for Cloudflare's rate limit until %@"),
                            resumeAt.formatted(date: .omitted, time: .standard)))
                Button {
                    appState.purgeWaiter.cancelAll()
                } label: {
                    Text("purgeWait.stop", bundle: .main)
                }
            }
            Divider()
        }

        Section {
            if favorites.isEmpty {
                Text("menuBar.noFavorites", bundle: .main)
            } else {
                ForEach(favorites) { zone in
                    Button {
                        Task { await MenuBarPurge.confirmAndPurge(zone: zone, appState: appState) }
                    } label: {
                        Text(String(format: String(localized: "menu.purge.favorite",
                                                   defaultValue: "Purge %@…"), zone.name))
                    }
                }
            }
        } header: {
            Text("zoneList.favorites", bundle: .main)
        }

        additionalSections

        Divider()

        if let latest = appState.purgeHistory.latest {
            Text(Self.lastPurgeLine(latest))
        } else {
            Text("menuBar.noPurges", bundle: .main)
        }

        Divider()

        Button {
            openMainWindow()
        } label: {
            Text("menuBar.open", bundle: .main)
        }
        Button {
            NSApp.terminate(nil)
        } label: {
            Text("menuBar.quit", bundle: .main)
        }
        .keyboardShortcut("q")
    }

    static func lastPurgeLine(_ event: PurgeHistoryStore.Event) -> String {
        let outcome = event.succeeded
            ? String(localized: "history.outcome.ok", defaultValue: "OK")
            : String(localized: "history.outcome.failed", defaultValue: "Failed")
        let when = event.timestamp.formatted(.relative(presentation: .named))
        return String(format: String(localized: "menuBar.lastPurge",
                                     defaultValue: "Last purge: %1$@ · %2$@ · %3$@"),
                      event.zoneName ?? event.zoneID, when, outcome)
    }

    private func openMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: {
            $0.identifier?.rawValue.hasPrefix(MainWindow.id) == true
        }) {
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: MainWindow.id)
        }
    }
}

enum MainWindow {
    static let id = "main"
}

/// Confirmation and purge for the menu bar extra. A `.menu`-style extra
/// can't present SwiftUI sheets, so it uses an alert with the same rules as
/// the app: Cancel is the default button (Return), Esc cancels, and the
/// destructive button answers ⌘⌫ (U-2).
@MainActor
enum MenuBarPurge {
    static func confirmAndPurge(zone: Zone, appState: AppState) async {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "purgeConfirm.title", defaultValue: "Purge \(zone.name)?")
        alert.informativeText = String(localized: "purgeConfirm.body")
        let cancel = alert.addButton(withTitle: String(localized: "action.cancel"))
        cancel.keyEquivalent = "\r"
        let purge = alert.addButton(withTitle: String(localized: "zoneDetail.purgeEverything.cta"))
        purge.hasDestructiveAction = true
        purge.keyEquivalent = "\u{8}"
        purge.keyEquivalentModifierMask = .command
        guard alert.runModal() == .alertSecondButtonReturn else { return }

        do {
            _ = try await appState.cacheService.purgeEverything(zoneID: zone.id)
            Announcer.announce(String(localized: "purge.toast.single", defaultValue: "Purged \(zone.name)"))
        } catch CloudflareAPIError.cancelled {
            // Stopped while waiting out the rate limit: the user's choice, not an error.
            Announcer.announce(String(localized: "purge.stopped", defaultValue: "Stopped. Nothing was purged."))
        } catch {
            let reason = ErrorDisplay.userMessage(for: error, operation: "menubar.purge")
            let message = String(localized: "purge.toast.singleFailed",
                                 defaultValue: "Couldn't purge \(zone.name): \(reason)")
            Announcer.announce(message)
            let failure = NSAlert()
            failure.alertStyle = .critical
            failure.messageText = message
            failure.runModal()
        }
    }
}
#endif
