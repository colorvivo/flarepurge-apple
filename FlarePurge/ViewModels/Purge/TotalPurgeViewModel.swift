import Foundation
import Observation
import CloudflareKit

@Observable
@MainActor
final class TotalPurgeViewModel {
    enum State: Equatable {
        case idle
        case confirming
        case purging
        case success(purgeID: String)
        case failure(String)
    }

    var state: State = .idle
    let zone: Zone
    private let appState: AppState

    init(zone: Zone, appState: AppState) {
        self.zone = zone
        self.appState = appState
    }

    func requestConfirmation() {
        state = .confirming
    }

    func cancel() {
        state = .idle
    }

    func commit() async {
        state = .purging
        do {
            let result = try await appState.cacheService.purgeEverything(zoneID: zone.id)
            state = .success(purgeID: result.id)
        } catch {
            state = .failure(ErrorDisplay.userMessage(for: error, operation: "purge.total.commit"))
        }
    }
}
