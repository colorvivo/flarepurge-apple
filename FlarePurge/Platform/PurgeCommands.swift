#if os(macOS)
import SwiftUI
import CloudflareKit

/// What the zone table offers to the menu bar commands (U-5). Published with
/// `focusedSceneValue`, so the commands act on the frontmost main window.
struct ZoneTableCommands {
    let selectedZone: Zone?
    let isSearchFocused: Bool
    let select: (Zone) -> Void
    let focusSearch: () -> Void
    let reload: () -> Void
}

private struct ZoneTableCommandsKey: FocusedValueKey {
    typealias Value = ZoneTableCommands
}

extension FocusedValues {
    var zoneTableCommands: ZoneTableCommands? {
        get { self[ZoneTableCommandsKey.self] }
        set { self[ZoneTableCommandsKey.self] = newValue }
    }
}

/// The «Purge» menu (UX audit 2026-12, U-5). Every purge item opens the
/// same confirmation as a click; none purges directly.
///
/// - Purge Everything… ⌘⌫ — selected zone. Disabled while the search field
///   has focus (there ⌘⌫ deletes to the start of the line) and while a purge
///   sheet is open (there ⌘⌫ is the sheet's own button).
/// - Selective Purge… ⇧⌘P — selected zone.
/// - Favorite 1–9 ⌘1…⌘9 — in the user's favorites order.
/// - Find ⌘F, Reload ⌘R, History ⌘Y.
struct PurgeCommands: Commands {
    let appState: AppState
    @FocusedValue(\.zoneTableCommands) private var table
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandMenu(Text("menu.purge", bundle: .main)) {
            let selected = table?.selectedZone
            let sheetOpen = appState.presentedPurgeSheets > 0

            Button {
                if let selected { request(.purgeEverything, for: selected) }
            } label: {
                Text("menu.purge.everything", bundle: .main)
            }
            .keyboardShortcut(.delete, modifiers: .command)
            .disabled(selected == nil || sheetOpen || table?.isSearchFocused == true)

            Button {
                if let selected { request(.selectivePurge, for: selected) }
            } label: {
                Text("menu.purge.selective", bundle: .main)
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])
            .disabled(selected == nil || sheetOpen)

            Divider()

            let favorites = Array((appState.activeZoneList?.allFavorites ?? []).prefix(9))
            if favorites.isEmpty {
                Text("menu.purge.noFavorites", bundle: .main)
            } else {
                ForEach(Array(favorites.enumerated()), id: \.element.id) { index, zone in
                    Button {
                        table?.select(zone)
                        request(.purgeEverything, for: zone)
                    } label: {
                        Text(String(format: String(localized: "menu.purge.favorite",
                                                   defaultValue: "Purge %@…"), zone.name))
                    }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                    .disabled(table == nil || sheetOpen)
                }
            }

            Divider()

            Button {
                table?.focusSearch()
            } label: {
                Text("menu.find", bundle: .main)
            }
            .keyboardShortcut("f", modifiers: .command)
            .disabled(table == nil)

            Button {
                table?.reload()
            } label: {
                Text("menu.reload", bundle: .main)
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(table == nil)

            Button {
                openWindow(id: HistoryWindow.id)
            } label: {
                Text("menu.history", bundle: .main)
            }
            .keyboardShortcut("y", modifiers: .command)
        }
    }

    private func request(_ action: ZoneCommandRequest.Action, for zone: Zone) {
        appState.zoneCommand = ZoneCommandRequest(zoneID: zone.id, action: action)
    }
}

enum HistoryWindow {
    static let id = "flarepurge-history"
}
#endif
