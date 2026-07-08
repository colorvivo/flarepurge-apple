import Foundation
import Observation

/// In-memory purge history — per iOS 1.6.0 decision C3 (volatile only).
/// Stores last 20 purge events across the current process lifetime.
/// Zero persistence: the store is recreated from scratch every launch.
/// Thread-safe via `@MainActor` — all mutations happen from UI code.
@MainActor
@Observable
final class PurgeHistoryStore {
    static let shared = PurgeHistoryStore()

    struct Event: Identifiable, Hashable {
        enum Kind: Hashable {
            case everything
            case urls(count: Int)
            case hosts(count: Int)
        }

        enum Outcome: Hashable {
            case ok
            case failed(String)
        }

        let id = UUID()
        let zoneID: String
        let kind: Kind
        let timestamp: Date
        let outcome: Outcome
    }

    private(set) var events: [Event] = []

    private let capacity = 20

    private init() {}

    func record(zoneID: String, kind: Event.Kind, outcome: Event.Outcome = .ok) {
        let event = Event(
            zoneID: zoneID,
            kind: kind,
            timestamp: .now,
            outcome: outcome
        )
        events.insert(event, at: 0)
        if events.count > capacity {
            events = Array(events.prefix(capacity))
        }
    }

    func events(forZone zoneID: String, limit: Int = 3) -> [Event] {
        events.filter { $0.zoneID == zoneID }.prefix(limit).map { $0 }
    }
}
