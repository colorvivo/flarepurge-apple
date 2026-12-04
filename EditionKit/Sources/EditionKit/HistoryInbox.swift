import Foundation

/// History entries written by another process of the app (an app
/// extension) for the app to add to its purge history the next time it is
/// active. A JSON file in a container the app and its extensions share;
/// writes and reads are coordinated so neither side loses an entry. It never
/// holds tokens, only what the history shows.
public struct HistoryInbox: Sendable {
    public let fileURL: URL
    /// Entries kept at most; the oldest go first.
    public static let maxEntries = 100

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// `Library/Application Support/history-inbox.json` in `container`.
    public init(container: URL) {
        self.fileURL = container
            .appendingPathComponent("Library/Application Support", isDirectory: true)
            .appendingPathComponent("history-inbox.json", isDirectory: false)
    }

    /// Adds `entry` (with its date) to the inbox.
    public func append(_ entry: HistoryEntry) throws {
        try coordinate { url in
            var entries = Self.read(url)
            entries.append(entry)
            if entries.count > Self.maxEntries { entries.removeFirst(entries.count - Self.maxEntries) }
            try Self.write(entries, to: url)
        }
    }

    /// Takes every entry out of the inbox, oldest first.
    public func drain() -> [HistoryEntry] {
        var drained: [HistoryEntry] = []
        try? coordinate { url in
            drained = Self.read(url)
            if !drained.isEmpty { try? FileManager.default.removeItem(at: url) }
        }
        return drained
    }

    private func coordinate(_ body: (URL) throws -> Void) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        var coordinationError: NSError?
        var bodyError: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: fileURL, options: .forMerging,
                                                         error: &coordinationError) { url in
            do { try body(url) } catch { bodyError = error }
        }
        if let coordinationError { throw coordinationError }
        if let bodyError { throw bodyError }
    }

    private static func read(_ url: URL) -> [HistoryEntry] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([HistoryEntry].self, from: data)) ?? []
    }

    private static func write(_ entries: [HistoryEntry], to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        #if os(iOS)
        try encoder.encode(entries).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try encoder.encode(entries).write(to: url, options: [.atomic])
        #endif
    }
}
