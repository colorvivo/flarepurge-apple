import Foundation
import Network

/// Watches the network path (UX audit 2026-12, U-13) so "connected" means
/// something: the Mac status strip and the iPhone zone list say so when the
/// device is offline, instead of a permanently green dot.
final class NetworkMonitor: @unchecked Sendable {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.colorvivo.flarepurge.network")

    /// Calls `onChange` on the main actor with `true` when a usable path exists.
    func start(onChange: @escaping @MainActor (Bool) -> Void) {
        monitor.pathUpdateHandler = { path in
            let online = path.status == .satisfied
            Task { @MainActor in onChange(online) }
        }
        monitor.start(queue: queue)
    }

    deinit {
        monitor.cancel()
    }
}
