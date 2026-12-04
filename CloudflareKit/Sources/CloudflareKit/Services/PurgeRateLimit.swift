import Foundation
import Observation

/// Cloudflare's per-request purge limits.
///
/// Every plan takes up to 100 hostnames, tags, prefixes or URLs per purge
/// (or invalidate) request; Enterprise takes 500 URLs, which we don't rely
/// on because the plan name alone doesn't prove the account's limit:
/// https://developers.cloudflare.com/cache/how-to/purge-cache/#availability-and-limits
public enum PurgeLimits {
    public static let maxItemsPerRequest = 100

    /// `items` split in consecutive groups of at most `size`, in order.
    public static func batches<Element>(_ items: [Element], size: Int = maxItemsPerRequest) -> [[Element]] {
        let size = max(1, size)
        return stride(from: 0, to: items.count, by: size).map {
            Array(items[$0..<Swift.min($0 + size, items.count)])
        }
    }
}

/// Waiting out Cloudflare's purge rate limit instead of failing.
///
/// Purge and invalidate share one budget per account and plan. Free: 5
/// hostname, tag, prefix or "everything" requests per minute (bucket of 25);
/// paid plans several per second. When the bucket is empty Cloudflare
/// answers `429` (or error 1134, "Rate limit reached") and the request must
/// wait for a new token:
/// https://developers.cloudflare.com/cache/how-to/purge-cache/#availability-and-limits
public enum PurgeRateLimit {
    /// Waits allowed for one request before it is reported as rate limited.
    /// The same in the Apple, Android and Windows apps: 5 waits of at most
    /// 2 minutes each.
    public static let maxWaitsPerRequest = 5
    /// The longest single wait accepted (2 minutes). When Cloudflare asks for
    /// more, the request fails with the rate-limit message (it says how long)
    /// instead of keeping the user waiting for minutes.
    public static let longestWait: TimeInterval = 120
    /// Cloudflare's code for "Rate limit reached" in the error body.
    public static let rateLimitErrorCode = 1134

    /// Whether `error` means "rate limit reached", and the wait Cloudflare
    /// asked for (`Retry-After`), if any.
    public static func rateLimitWait(for error: CloudflareAPIError) -> (isRateLimit: Bool, retryAfter: TimeInterval?) {
        switch error {
        case .rateLimited(let retryAfter): return (true, retryAfter)
        case .serverError(_, let cfCode, _) where cfCode == rateLimitErrorCode: return (true, nil)
        default: return (false, nil)
        }
    }

    /// Seconds to wait when Cloudflare does not say: one token of the Free
    /// bucket every 12 s (5 per minute); paid plans refill several per
    /// second. Unknown plans are treated as Free.
    public static func defaultWait(planName: String?) -> TimeInterval {
        guard let planName, !planName.isEmpty else { return 12 }
        return planName.lowercased().contains("free") ? 12 : 1
    }

    /// How long to wait before sending again after `error`, or `nil` when the
    /// request should fail now: not a rate limit, `attempt` waits already
    /// spent, or a wait longer than `longestWait`.
    public static func secondsToWait(after error: Error, planName: String?, attempt: Int) -> TimeInterval? {
        guard attempt < maxWaitsPerRequest else { return nil }
        let limit = rateLimitWait(for: apiError(from: error))
        guard limit.isRateLimit else { return nil }
        let seconds = max(1, limit.retryAfter ?? defaultWait(planName: planName))
        return seconds <= longestWait ? seconds : nil
    }

    /// Any error as the `CloudflareAPIError` the app shows.
    public static func apiError(from error: Error) -> CloudflareAPIError {
        if let apiError = error as? CloudflareAPIError { return apiError }
        if error is CancellationError { return .cancelled }
        return .unknown(String(describing: error))
    }

    /// Runs `operation`, and when it hits the rate limit, waits with `wait`
    /// (which shows the countdown) and sends it again. A wait that is cut
    /// short (the user cancelled) ends in `CloudflareAPIError.cancelled`:
    /// the request was not sent and can be retried as it is.
    public static func perform<T>(
        planName: String?,
        wait: (TimeInterval) async throws -> Void,
        _ operation: () async throws -> T
    ) async throws -> T {
        var attempt = 0
        while true {
            do {
                return try await operation()
            } catch {
                guard !Task.isCancelled,
                      let seconds = secondsToWait(after: error, planName: planName, attempt: attempt) else {
                    throw error
                }
                do {
                    try await wait(seconds)
                } catch {
                    throw CloudflareAPIError.cancelled
                }
                attempt += 1
            }
        }
    }
}

/// The waits in progress, for a countdown the user can see and cancel.
///
/// Purges that hit the rate limit call `wait(_:)`; screens show
/// `resumeAt` while it is set. `cancelAll()` ends every wait at once: the
/// purges that were waiting fail with `CloudflareAPIError.cancelled`, so
/// they are left to retry.
@MainActor
@Observable
public final class PurgeRateLimitWaiter {
    /// When the last of the current waits ends; `nil` when nothing waits.
    public private(set) var resumeAt: Date?
    /// How many purges are waiting.
    public private(set) var waitingCount = 0

    @ObservationIgnored private var waits: [UUID: (until: Date, task: Task<Void, Error>)] = [:]
    @ObservationIgnored private let sleep: @Sendable (TimeInterval) async throws -> Void
    @ObservationIgnored private let now: () -> Date

    public init(
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) },
        now: @escaping () -> Date = Date.init
    ) {
        self.sleep = sleep
        self.now = now
    }

    public var isWaiting: Bool { resumeAt != nil }

    /// Waits `seconds`, visibly. Throws `CancellationError` when cancelled
    /// (by `cancelAll()` or by cancelling the calling task).
    public func wait(_ seconds: TimeInterval) async throws {
        let id = UUID()
        let sleep = self.sleep
        let task = Task<Void, Error> { try await sleep(seconds) }
        waits[id] = (now().addingTimeInterval(seconds), task)
        update()
        defer {
            waits[id] = nil
            update()
        }
        try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
        try Task.checkCancellation()
    }

    /// Ends every wait now.
    public func cancelAll() {
        for wait in waits.values { wait.task.cancel() }
    }

    private func update() {
        waitingCount = waits.count
        resumeAt = waits.values.map(\.until).max()
    }
}
