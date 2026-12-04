import Foundation
import CloudflareKit

/// The single place where purges are recorded in the history (UX audit
/// 2026-12, U-4). It wraps the cache service every screen uses, so the zone
/// list, the detail, selective purges, account and favorites bulk purges, the
/// Mac menus and the menu bar extra are all recorded the same way, without
/// each screen remembering to do it.
struct HistoryRecordingCacheService: CacheServicing {
    /// What gets recorded; the recorder resolves the zone name and account.
    struct Record: Sendable {
        let zoneID: String
        let kind: PurgeHistoryStore.Event.Kind
        let failure: String?
    }

    let inner: any CacheServicing
    let recorder: @Sendable (Record) async -> Void

    func purgeEverything(zoneID: String) async throws -> CachePurgeResult {
        do {
            let result = try await inner.purgeEverything(zoneID: zoneID)
            await recorder(Record(zoneID: zoneID, kind: .everything, failure: nil))
            return result
        } catch {
            await recordFailure(error, zoneID: zoneID, kind: .everything)
            throw error
        }
    }

    func purgeURLs(zoneID: String, urls: [String]) async throws -> CachePurgeBatchResult {
        do {
            let batch = try await inner.purgeURLs(zoneID: zoneID, urls: urls)
            let failure = batch.chunks.first(where: { !$0.isSuccess })?.failure
            let purged = batch.chunks.filter(\.isSuccess).reduce(0) { $0 + $1.urlCount }
            if batch.isFullSuccess {
                await recorder(Record(zoneID: zoneID, kind: .urls(count: purged), failure: nil))
            } else {
                // Partial or total failure: one failed event with the URLs
                // that did not go through, so "last purge" stays honest.
                let failedCount = urls.count - purged
                let message = failure.map { ErrorDisplay.message(for: $0) } ?? ErrorDisplay.message(for: CloudflareAPIError.unknown(""))
                if purged > 0 {
                    await recorder(Record(zoneID: zoneID, kind: .urls(count: purged), failure: nil))
                }
                // URLs left unsent because the user stopped the wait on the
                // rate limit are not a failed purge (nothing was sent).
                if failure != .cancelled {
                    await recorder(Record(zoneID: zoneID, kind: .urls(count: failedCount), failure: message))
                }
            }
            return batch
        } catch {
            await recordFailure(error, zoneID: zoneID, kind: .urls(count: urls.count))
            throw error
        }
    }

    func purgeHosts(zoneID: String, hosts: [String]) async throws -> CachePurgeResult {
        do {
            let result = try await inner.purgeHosts(zoneID: zoneID, hosts: hosts)
            await recorder(Record(zoneID: zoneID, kind: .hosts(count: hosts.count), failure: nil))
            return result
        } catch {
            await recordFailure(error, zoneID: zoneID, kind: .hosts(count: hosts.count))
            throw error
        }
    }

    private func recordFailure(_ error: Error, zoneID: String, kind: PurgeHistoryStore.Event.Kind) async {
        // A cancelled task is not a failed purge: nothing was sent, or the
        // user walked away; don't fill the history with it.
        if error is CancellationError { return }
        if let apiError = error as? CloudflareAPIError, case .cancelled = apiError { return }
        await recorder(Record(zoneID: zoneID, kind: kind, failure: ErrorDisplay.message(for: error)))
    }
}
