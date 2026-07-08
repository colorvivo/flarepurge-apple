import Foundation
@testable import FlarePurge

/// Thread-safe in-memory substitute for CloudKit used by FavoritesRepositoryTests.
actor MockCloudKitDatabase: CloudKitDatabaseProviding {
    private var favorites: Set<String> = []
    private(set) var fetchCalls = 0
    private(set) var addCalls: [String] = []
    private(set) var removeCalls: [String] = []
    var fetchError: Error?
    var addError: Error?
    var removeError: Error?

    init(initial: Set<String> = []) {
        self.favorites = initial
    }

    func seedFavorites(_ ids: Set<String>) {
        favorites = ids
    }

    func fetchFavoriteZoneIDs() async throws -> [String] {
        fetchCalls += 1
        if let fetchError { throw fetchError }
        return Array(favorites)
    }

    func addFavorite(zoneID: String) async throws {
        addCalls.append(zoneID)
        if let addError { throw addError }
        favorites.insert(zoneID)
    }

    func removeFavorite(zoneID: String) async throws {
        removeCalls.append(zoneID)
        if let removeError { throw removeError }
        favorites.remove(zoneID)
    }
}
