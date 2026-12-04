import Foundation
import Observation
import CloudflareKit

/// Persistent, device-local purge history (UX audit 2026-12, U-4).
///
/// - Every purge is recorded in one place, `HistoryRecordingCacheService`,
///   which wraps the cache service all screens use (list, detail, selective,
///   account and favorites bulk purges, Mac menus and the menu bar extra).
/// - Kept as JSON in the App Group container (Application Support), never
///   synced: at most `maxEvents` events and none older than `maxAge`.
/// - Clearable from Settings.
@MainActor
@Observable
final class PurgeHistoryStore {
    struct Event: Identifiable, Hashable, Codable {
        enum Kind: Hashable, Codable {
            case everything
            case urls(count: Int)
            case hosts(count: Int)
            /// A purge the linked edition recorded, described by the edition
            /// itself (already localized when recorded).
            case described(summary: String, systemImage: String)
        }

        enum Outcome: Hashable, Codable {
            case ok
            case failed(String)
        }

        var id = UUID()
        let zoneID: String
        /// Zone name at the time of the purge (the zone may disappear later).
        var zoneName: String?
        /// Label of the FlarePurge account (token) that purged.
        var accountLabel: String?
        let kind: Kind
        let timestamp: Date
        let outcome: Outcome
        /// Where the purge was started when not from the app's own screens
        /// (a link, or a place the edition adds), already localized.
        var source: String?

        var succeeded: Bool {
            if case .ok = outcome { return true }
            return false
        }
    }

    static let maxEvents = 500
    static let maxAge: TimeInterval = 90 * 86_400

    private(set) var events: [Event] = []
    /// Last successful purge per zone, kept in step with `events` so table
    /// rows don't scan the whole history (P-7).
    @ObservationIgnored private(set) var lastSuccess: [String: Date] = [:]

    /// Last known name of every zone the app has listed, so an event reads
    /// "example.com" even when the purging screen only knows the ID.
    @ObservationIgnored private var names: [String: String] = [:]

    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private let now: () -> Date

    /// `fileURL == nil` keeps the history in memory only (demo mode, tests).
    init(fileURL: URL?, now: @escaping () -> Date = Date.init) {
        self.fileURL = fileURL
        self.now = now
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let stored = try? Self.decoder.decode([Event].self, from: data) {
            events = stored
            prune()
        }
        rebuildIndex()
    }

    /// `Library/Application Support/purge-history.json` in the App Group
    /// container, falling back to the app's own Application Support folder.
    static func defaultFileURL(fileManager: FileManager = .default) -> URL? {
        let base = fileManager.containerURL(forSecurityApplicationGroupIdentifier: Constants.App.appGroupID)?
            .appendingPathComponent("Library/Application Support", isDirectory: true)
            ?? fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        return base?.appendingPathComponent("purge-history.json", isDirectory: false)
    }

    // MARK: - Writes

    func record(
        zoneID: String,
        zoneName: String? = nil,
        accountLabel: String? = nil,
        kind: Event.Kind,
        outcome: Event.Outcome = .ok,
        timestamp: Date? = nil,
        source: String? = nil
    ) {
        let event = Event(
            zoneID: zoneID,
            zoneName: zoneName,
            accountLabel: accountLabel,
            kind: kind,
            timestamp: timestamp ?? now(),
            outcome: outcome,
            source: source
        )
        // Entries recorded elsewhere (an extension) may be older than the
        // newest one: keep the list newest first.
        let index = events.firstIndex(where: { $0.timestamp <= event.timestamp }) ?? events.endIndex
        events.insert(event, at: index)
        prune()
        rebuildIndex()
        scheduleSave()
    }

    func clear() {
        events = []
        rebuildIndex()
        scheduleSave()
    }

    func rememberNames(of zones: [Zone]) {
        for zone in zones { names[zone.id] = zone.name }
    }

    func knownName(of zoneID: String) -> String? {
        names[zoneID] ?? events.first(where: { $0.zoneID == zoneID && $0.zoneName != nil })?.zoneName
    }

    // MARK: - Reads

    func events(forZone zoneID: String, limit: Int = 3) -> [Event] {
        Array(events.lazy.filter { $0.zoneID == zoneID }.prefix(limit))
    }

    func lastSuccessfulPurge(zoneID: String) -> Date? {
        _ = events.count  // observe changes
        return lastSuccess[zoneID]
    }

    var latest: Event? { events.first }

    // MARK: - Persistence

    /// Writes after the current burst of records (a bulk purge records many
    /// events in a row) and off the main actor.
    func flush() async {
        saveTask?.cancel()
        await Self.write(events, to: fileURL)
    }

    private func scheduleSave() {
        guard fileURL != nil else { return }
        saveTask?.cancel()
        let snapshot = events
        let url = fileURL
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await Self.write(snapshot, to: url)
        }
    }

    private nonisolated static func write(_ events: [Event], to url: URL?) async {
        guard let url else { return }
        await Task.detached(priority: .utility) {
            do {
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                let encoder = JSONEncoder()
                encoder.dateEncodingStrategy = .iso8601
                let data = try encoder.encode(events)
                try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            } catch {
                ErrorDisplay.log(error, operation: "history.save")
            }
        }.value
    }

    private func prune() {
        let cutoff = now().addingTimeInterval(-Self.maxAge)
        events.removeAll { $0.timestamp < cutoff }
        if events.count > Self.maxEvents {
            events.removeLast(events.count - Self.maxEvents)
        }
    }

    private func rebuildIndex() {
        var index: [String: Date] = [:]
        for event in events where event.succeeded && index[event.zoneID] == nil {
            index[event.zoneID] = event.timestamp
        }
        lastSuccess = index
    }

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
