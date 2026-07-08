import Foundation
import Observation
import CloudflareKit

@Observable
@MainActor
final class SelectivePurgeViewModel {
    enum Target {
        case urls
        case hosts
    }

    enum State: Equatable {
        case idle
        case purging
        case success(purgeID: String, count: Int)
        case failure(String)
    }

    var target: Target = .urls
    var entries: [String] = []
    var draft: String = ""
    var state: State = .idle

    let zone: Zone
    private let appState: AppState

    init(zone: Zone, appState: AppState) {
        self.zone = zone
        self.appState = appState
    }

    func addDraft() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        entries.append(trimmed)
        draft = ""
    }

    func remove(at index: Int) {
        guard entries.indices.contains(index) else { return }
        entries.remove(at: index)
    }

    func submit() async {
        guard !entries.isEmpty else { return }
        state = .purging
        do {
            switch target {
            case .urls:
                let batch = try await appState.cacheService.purgeURLs(zoneID: zone.id, urls: entries)
                if batch.isFullSuccess {
                    state = .success(purgeID: batch.firstPurgeID ?? "", count: entries.count)
                } else if batch.successCount > 0 {
                    let message = String(
                        format: String(
                            localized: "selective.partialFailure",
                            defaultValue: "%d of %d batches purged; %d failed. Retry the failures."
                        ),
                        batch.successCount, batch.chunks.count, batch.failureCount
                    )
                    if let failure = batch.firstFailure {
                        ErrorDisplay.log(failure, operation: "purge.selective.submit.partial")
                    }
                    state = .failure(message)
                } else if let failure = batch.firstFailure {
                    state = .failure(ErrorDisplay.userMessage(for: failure, operation: "purge.selective.submit"))
                } else {
                    state = .failure(ErrorDisplay.userMessage(for: CloudflareAPIError.unknown(""), operation: "purge.selective.submit"))
                }
            case .hosts:
                let result = try await appState.cacheService.purgeHosts(zoneID: zone.id, hosts: entries)
                state = .success(purgeID: result.id, count: entries.count)
            }
        } catch {
            state = .failure(ErrorDisplay.userMessage(for: error, operation: "purge.selective.submit"))
        }
    }
}
