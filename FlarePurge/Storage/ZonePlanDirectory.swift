import Foundation
import CloudflareKit

/// The Cloudflare plan of every zone the app has loaded, readable from any
/// thread. Purges use it to pick the default wait on the rate limit when
/// Cloudflare doesn't send `Retry-After` (Free refills one request every
/// 12 s; paid plans several per second).
final class ZonePlanDirectory: @unchecked Sendable {
    private let lock = NSLock()
    private var plans: [String: String] = [:]

    func remember(_ zones: [Zone]) {
        lock.lock()
        defer { lock.unlock() }
        for zone in zones {
            if let plan = zone.planName { plans[zone.id] = plan }
        }
    }

    func planName(ofZone zoneID: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return plans[zoneID]
    }
}
