import Foundation
import Observation

/// What happened to one batch of a run.
public struct PurgeBatchOutcome: Equatable, Sendable {
    public let items: [String]
    /// Cloudflare's request ID when it was accepted.
    public let requestID: String?
    /// The error, when it was not accepted.
    public let failure: CloudflareAPIError?
    /// Not sent because the run was stopped or a previous batch failed in a
    /// way that would fail them all.
    public let notSent: Bool

    public init(items: [String], requestID: String?, failure: CloudflareAPIError?, notSent: Bool) {
        self.items = items
        self.requestID = requestID
        self.failure = failure
        self.notSent = notSent
    }

    public var accepted: Bool { failure == nil && !notSent }
}

/// The result of a run.
public struct PurgeBatchReport: Equatable, Sendable {
    public let outcomes: [PurgeBatchOutcome]
    public let cancelled: Bool

    public init(outcomes: [PurgeBatchOutcome], cancelled: Bool) {
        self.outcomes = outcomes
        self.cancelled = cancelled
    }

    public var acceptedBatches: Int { outcomes.filter(\.accepted).count }
    public var isFullSuccess: Bool { !outcomes.isEmpty && acceptedBatches == outcomes.count }
    public var acceptedItems: [String] { outcomes.filter(\.accepted).flatMap(\.items) }
    /// Everything that did not go through (failed or not sent), in order:
    /// sending these again retries exactly what is missing.
    public var pendingItems: [String] { outcomes.filter { !$0.accepted }.flatMap(\.items) }
    public var firstFailure: CloudflareAPIError? { outcomes.lazy.compactMap(\.failure).first }
}

/// Sends batches one after another, waiting visibly when Cloudflare's rate
/// limit is hit instead of failing (see `PurgeRateLimit`). The phase says
/// which batch is being sent and, while waiting, until when.
@MainActor
@Observable
public final class PurgeBatchRunner {
    public enum Phase: Equatable {
        case idle
        case sending(batch: Int, of: Int)
        /// Waiting for the rate limit before sending `batch`.
        case waiting(until: Date, batch: Int, of: Int)
        case finished(PurgeBatchReport)
    }

    /// Sends one batch (its items and its index) and returns Cloudflare's
    /// request ID, if the answer has one.
    public typealias Sender = @MainActor (_ items: [String], _ index: Int) async throws -> String?

    public private(set) var phase: Phase = .idle

    @ObservationIgnored private let sleep: @Sendable (TimeInterval) async throws -> Void
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var task: Task<PurgeBatchReport, Never>?

    public init(
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) },
        now: @escaping () -> Date = Date.init
    ) {
        self.sleep = sleep
        self.now = now
    }

    public var isRunning: Bool {
        switch phase {
        case .sending, .waiting: return true
        case .idle, .finished: return false
        }
    }

    /// Errors after which the remaining batches would fail the same way.
    public static func stopsTheRun(_ error: CloudflareAPIError) -> Bool {
        switch error {
        case .unauthorized, .forbidden, .certificatePinningFailed, .notFound, .networkUnavailable, .cancelled:
            return true
        case .rateLimited, .serverError:
            // A rate limit still there after the allowed waits would hit
            // the next batch too.
            return PurgeRateLimit.rateLimitWait(for: error).isRateLimit
        default:
            return false
        }
    }

    /// Runs every batch to the end (or until `cancel()`), updating `phase`.
    /// A batch may be empty (a request without items, such as "everything").
    @discardableResult
    public func run(_ batches: [[String]], planName: String?, send: @escaping Sender) async -> PurgeBatchReport {
        let task = Task { await self.execute(batches, planName: planName, send: send) }
        self.task = task
        let report = await task.value
        self.task = nil
        phase = .finished(report)
        return report
    }

    public func cancel() {
        task?.cancel()
    }

    public func reset() {
        guard !isRunning else { return }
        phase = .idle
    }

    private func execute(_ batches: [[String]], planName: String?, send: Sender) async -> PurgeBatchReport {
        var outcomes: [PurgeBatchOutcome] = []
        let total = batches.count
        var stop = false
        for (index, items) in batches.enumerated() {
            if stop || Task.isCancelled {
                outcomes.append(.init(items: items, requestID: nil, failure: nil, notSent: true))
                continue
            }
            phase = .sending(batch: index + 1, of: total)
            do {
                let id = try await PurgeRateLimit.perform(planName: planName, wait: { seconds in
                    self.phase = .waiting(until: self.now().addingTimeInterval(seconds), batch: index + 1, of: total)
                    try await self.sleep(seconds)
                    self.phase = .sending(batch: index + 1, of: total)
                }, {
                    try await send(items, index)
                })
                outcomes.append(.init(items: items, requestID: id, failure: nil, notSent: false))
            } catch {
                let apiError = PurgeRateLimit.apiError(from: error)
                if case .cancelled = apiError {
                    outcomes.append(.init(items: items, requestID: nil, failure: nil, notSent: true))
                } else {
                    outcomes.append(.init(items: items, requestID: nil, failure: apiError, notSent: false))
                }
                if Self.stopsTheRun(apiError) { stop = true }
            }
        }
        return PurgeBatchReport(outcomes: outcomes, cancelled: Task.isCancelled)
    }

    /// `result.id` of Cloudflare's `{success, result: {id}}` answer.
    public static func requestID(in data: Data) -> String? {
        struct Result: Decodable, Sendable { let id: String }
        return (try? JSONDecoder().decode(APIResponse<Result>.self, from: data))?.result?.id
    }
}
