import Foundation

public actor RateLimiter {
    public struct Config: Sendable {
        public let maxRetries: Int
        public let baseDelay: TimeInterval
        public let maxDelay: TimeInterval
        public let jitterRange: ClosedRange<Double>

        public static let `default` = Config(
            maxRetries: 4,
            baseDelay: 1.0,
            maxDelay: 60.0,
            jitterRange: 0.0...0.5
        )

        public init(maxRetries: Int, baseDelay: TimeInterval, maxDelay: TimeInterval, jitterRange: ClosedRange<Double>) {
            self.maxRetries = maxRetries
            self.baseDelay = baseDelay
            self.maxDelay = maxDelay
            self.jitterRange = jitterRange
        }
    }

    private let config: Config

    public init(config: Config = .default) {
        self.config = config
    }

    public func backoffDelay(attempt: Int, retryAfter: TimeInterval?) -> TimeInterval {
        if let retryAfter { return min(retryAfter, config.maxDelay) }
        let exponential = config.baseDelay * pow(2.0, Double(attempt))
        let jitter = Double.random(in: config.jitterRange)
        return min(exponential + jitter, config.maxDelay)
    }

    public func shouldRetry(attempt: Int, error: CloudflareAPIError) -> Bool {
        guard attempt < config.maxRetries else { return false }
        return error.isRetriable
    }
}
