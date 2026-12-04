import Foundation

/// Favorite changes made from the UI, with undo. Shared by the zone list
/// view model and the zone detail, which has no view model of its own.
@MainActor
enum FavoriteActions {
    static func toggle(zoneID: String, in repository: FavoritesRepository, undoManager: UndoManager?) {
        set(zoneID: zoneID, isFavorite: !repository.isFavorite(zoneID), at: nil,
            in: repository, undoManager: undoManager)
    }

    /// Applies the change and registers its inverse, which registers its own
    /// inverse in turn, so undo and redo both work. Undoing a removal puts
    /// the favorite back where it was.
    static func set(
        zoneID: String,
        isFavorite: Bool,
        at index: Int?,
        in repository: FavoritesRepository,
        undoManager: UndoManager?
    ) {
        let wasFavorite = repository.isFavorite(zoneID)
        guard wasFavorite != isFavorite else { return }
        let previousIndex = repository.orderIndex(of: zoneID)
        repository.setFavorite(zoneID: zoneID, isFavorite: isFavorite, at: index)
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: repository) { repository in
            MainActor.assumeIsolated {
                set(zoneID: zoneID, isFavorite: wasFavorite, at: previousIndex,
                    in: repository, undoManager: undoManager)
            }
        }
        undoManager.setActionName(isFavorite
            ? String(localized: "zoneRow.a11y.addFavorite", defaultValue: "Add to favorites")
            : String(localized: "zoneRow.a11y.removeFavorite", defaultValue: "Remove from favorites"))
    }
}
