import SwiftUI
import CloudflareKit

/// Star that shows and toggles the real favorite state of a zone. Reads the
/// shared repository, so it stays in step with the list, the Mac table and
/// the bulk-purge menus. Used in the zone detail (UX audit 2026-12, U-10:
/// the detail used to show a filled, inert star for every zone).
struct FavoriteStarButton: View {
    @Environment(AppState.self) private var appState
    @Environment(\.undoManager) private var undoManager
    let zone: Zone
    var size: CGFloat = 22

    var body: some View {
        let isFavorite = appState.favoritesRepository.isFavorite(zone.id)
        Button {
            FavoriteActions.toggle(zoneID: zone.id, in: appState.favoritesRepository, undoManager: undoManager)
            Haptic.lightSelection.play()
        } label: {
            star(filled: isFavorite)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(isFavorite ? "zoneRow.a11y.removeFavorite" : "zoneRow.a11y.addFavorite", bundle: .main))
        .accessibilityAddTraits(isFavorite ? .isSelected : [])
        .help(Text(isFavorite ? "zoneRow.a11y.removeFavorite" : "zoneRow.a11y.addFavorite", bundle: .main))
    }

    @ViewBuilder
    private func star(filled: Bool) -> some View {
        #if os(iOS)
        IOSStarIcon(filled: filled, size: size)
        #else
        Image(systemName: filled ? "star.fill" : "star")
            .fpFont(size: size, weight: .regular)
            .foregroundStyle(filled ? FPColor.accentText : Color.secondary)
        #endif
    }
}
