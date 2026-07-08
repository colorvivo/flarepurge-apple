import Foundation
import CloudflareKit

/// Persists the most recently fetched zone list per StoredAccount so the
/// app can paint the list instantly on launch and run the network fetch
/// in the background. Cache misses fall back to the normal loading flow.
///
/// The cache is stored under the App Group shared container's
/// Library/Caches directory — the system is free to evict it under disk
/// pressure, which is the correct lifecycle for a best-effort mirror of
/// a remote source.
protocol ZoneCaching: Sendable {
    func load(accountID: String) -> CachedZones?
    func save(accountID: String, zones: [Zone]) throws
    func invalidate(accountID: String)
}

struct CachedZones: Codable, Sendable, Equatable {
    let zones: [Zone]
    let fetchedAt: Date
}

final class FileZoneCache: ZoneCaching, @unchecked Sendable {
    private let directory: URL?
    private let fileManager: FileManager
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(appGroupID: String = Constants.App.appGroupID, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        self.encoder = JSONEncoder()
        self.encoder.dateEncodingStrategy = .iso8601
        self.decoder = JSONDecoder()
        self.decoder.dateDecodingStrategy = .iso8601

        if let container = fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            self.directory = container
                .appendingPathComponent("Library/Caches/zones", isDirectory: true)
        } else {
            // No App Group (tests, simulator without entitlement): disable the
            // cache gracefully rather than writing to an unrelated location.
            self.directory = nil
        }
    }

    /// Explicit constructor for tests — injects a scratch directory and
    /// skips the App Group resolution entirely.
    init(directory: URL, fileManager: FileManager = .default) {
        self.directory = directory
        self.fileManager = fileManager
        self.encoder = JSONEncoder()
        self.encoder.dateEncodingStrategy = .iso8601
        self.decoder = JSONDecoder()
        self.decoder.dateDecodingStrategy = .iso8601
    }

    func load(accountID: String) -> CachedZones? {
        guard let url = fileURL(for: accountID),
              fileManager.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let cached = try? decoder.decode(CachedZones.self, from: data)
        else {
            return nil
        }
        return cached
    }

    func save(accountID: String, zones: [Zone]) throws {
        guard let url = fileURL(for: accountID) else { return }
        try ensureDirectory()
        let payload = CachedZones(zones: zones, fetchedAt: Date())
        let data = try encoder.encode(payload)
        try data.write(to: url, options: [.atomic])
    }

    func invalidate(accountID: String) {
        guard let url = fileURL(for: accountID) else { return }
        try? fileManager.removeItem(at: url)
    }

    // MARK: - Helpers

    private func fileURL(for accountID: String) -> URL? {
        guard let directory else { return nil }
        // StoredAccount.id is a UUID string, safe for path use.
        return directory.appendingPathComponent("\(accountID).json", isDirectory: false)
    }

    private func ensureDirectory() throws {
        guard let directory else { return }
        if !fileManager.fileExists(atPath: directory.path) {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }
}
