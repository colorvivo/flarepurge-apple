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

    private(set) var entries: [Entry] = []
    private(set) var isRunning: Bool = false
    /// Kept in step with each state change instead of scanning every entry
    /// three times per render of the progress view (P-6).
    private(set) var successCount = 0
    private(set) var failureCount = 0
    private(set) var pendingCount = 0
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
        // Never swap the backing array out from under an in-flight `run()`: the
        // task group captures an iterator over `entries.indices`, so replacing
        // `entries` mid-run could index past the end of the new array (crash).
        guard !isRunning else { return }
        entries = zones.map { Entry(zone: $0, state: .pending) }
        recount()
    }

    /// Puts the failed zones back in the queue, so `run()` retries only
    /// those (U-8). Zones left pending by a stop are retried too.
    func prepareRetry() {
        guard !isRunning else { return }
        for index in entries.indices {
            if case .failed = entries[index].state { entries[index].state = .pending }
        }
        recount()
    }

    private func setState(_ state: ZoneState, at index: Int) {
        adjustCount(for: entries[index].state, by: -1)
        entries[index].state = state
        adjustCount(for: state, by: 1)
    }

    private func adjustCount(for state: ZoneState, by delta: Int) {
        switch state {
        case .succeeded: successCount += delta
        case .failed: failureCount += delta
        case .pending: pendingCount += delta
        case .inflight: break
        }
    }

    private func recount() {
        var ok = 0, failed = 0, pending = 0
        for entry in entries {
            switch entry.state {
            case .succeeded: ok += 1
            case .failed: failed += 1
            case .pending: pending += 1
            case .inflight: break
            }
        }
        successCount = ok
        failureCount = failed
        pendingCount = pending
    }

    func run() async {
        guard !isRunning else { return }
        isRunning = true
        defer { isRunning = false }

        let cacheService = self.cacheService

        await withTaskGroup(of: (String, ZoneState).self) { group in
            // Only queued zones: a retry skips the ones already purged.
            var iterator = entries.indices.filter { entries[$0].state == .pending }.makeIterator()

            // Seed up to maxConcurrent zones, stopping early if the enclosing
            // task was cancelled. Cooperative cancellation stops scheduling new
            // work while in-flight purges finish and record their outcome.
            for _ in 0..<maxConcurrent {
                guard !Task.isCancelled, let index = iterator.next() else { break }
                let zoneID = entries[index].zone.id
                setState(.inflight, at: index)
                group.addTask { (zoneID, await Self.purge(zoneID: zoneID, using: cacheService)) }
            }

            for await (zoneID, outcome) in group {
                if let idx = entries.firstIndex(where: { $0.id == zoneID }) {
                    setState(outcome, at: idx)
                }
                // Refill from the queue unless cancelled.
                guard !Task.isCancelled, let next = iterator.next() else { continue }
                let nextID = entries[next].zone.id
                setState(.inflight, at: next)
                group.addTask { (nextID, await Self.purge(zoneID: nextID, using: cacheService)) }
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
}
