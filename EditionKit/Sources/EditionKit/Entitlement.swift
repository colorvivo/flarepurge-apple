import Foundation

/// The state of an optional entitlement, as an edition reports it.
public enum Entitlement: Equatable, Sendable {
    /// The edition has nothing to unlock (the free edition).
    case notApplicable
    /// Not known yet (for example, before the first check finished).
    case unknown
    case trial(until: Date)
    case active(renewsAt: Date?)
    case grace(until: Date)
    case billingRetry
    case expired
    case revoked

    /// Whether the entitlement currently grants access to what it unlocks.
    /// `billingRetry` does not: only an explicit grace period does.
    public var grantsAccess: Bool {
        switch self {
        case .trial, .active, .grace:
            return true
        case .notApplicable, .unknown, .billingRetry, .expired, .revoked:
            return false
        }
    }
}
