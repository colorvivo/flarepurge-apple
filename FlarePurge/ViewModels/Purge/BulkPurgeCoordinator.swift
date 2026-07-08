import Foundation
import Observation
import CloudflareKit

@Observable
@MainActor
final class BulkPurgeCoordinator {
    enum ZoneState: Equatable {
        case pending
        case inflight
        case succeeded(purgeID: String)
        case failed(String)
    }

    struct Entry: Identifiable, Equatable {
        let zone: Zone
        var state: ZoneState
        var id: String { zone.id }
    }

    var entries: [Entry] = []
    var isRunning: Bool = false
    private let cacheService: any CacheServicing
    private let maxConcurrent: Int

    init(cacheService: any CacheServicing, maxConcurrent: Int = 8) {
        self.cacheService = cacheService
        self.maxConcurrent = maxConcurrent
    }

    convenience init(appState: AppState, maxConcurrent: Int = 8) {
        self.init(cacheService: appState.cacheService, maxConcurrent: maxConcurrent)
    }

    func prepare(zones: [Zone]) {
        entries = zones.map { Entry(zone: $0, state: .pending) }
    }

    func run() async {
        guard !isRunning else { return }
        isRunning = true
        defer { isRunning = false }

        let cacheService = self.cacheService

        await withTaskGroup(of: (String, ZoneState).self) { group in
            var iterator = entries.indices.makeIterator()

            for _ in 0..<maxConcurrent {
                guard let index = iterator.next() else { break }
                let zoneID = entries[index].zone.id
                entries[index].state = .inflight
                group.addTask { (zoneID, await Self.purge(zoneID: zoneID, using: cacheService)) }
            }

            for await (zoneID, outcome) in group {
                if let idx = entries.firstIndex(where: { $0.id == zoneID }) {
                    entries[idx].state = outcome
                }
                if let next = iterator.next() {
                    let nextID = entries[next].zone.id
                    entries[next].state = .inflight
                    group.addTask { (nextID, await Self.purge(zoneID: nextID, using: cacheService)) }
                }
            }
        }
    }

    private static func purge(zoneID: String, using cacheService: any CacheServicing) async -> ZoneState {
        do {
            let result = try await cacheService.purgeEverything(zoneID: zoneID)
            return .succeeded(purgeID: result.id)
        } catch {
            return .failed(ErrorDisplay.userMessage(for: error, operation: "purge.bulk.zone"))
        }
    }

    var successCount: Int {
        entries.filter {
            if case .succeeded = $0.state { return true }
            return false
        }.count
    }

    var failureCount: Int {
        entries.filter {
            if case .failed = $0.state { return true }
            return false
        }.count
    }

    var pendingCount: Int {
        entries.filter {
            if case .pending = $0.state { return true }
            return false
        }.count
    }
}
