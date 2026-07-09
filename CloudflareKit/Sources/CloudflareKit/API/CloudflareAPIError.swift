import Foundation

public enum CloudflareAPIError: Error, Equatable, Sendable {
    case unauthorized(TokenProblem)
    case forbidden(missingScope: String?)
    case rateLimited(retryAfter: TimeInterval?)
    case notFound(resource: String)
    case networkUnavailable
    case timeout
    case certificatePinningFailed
    case decoding(String)
    case serverError(statusCode: Int, cfCode: Int?, message: String?)
    case cancelled
    case unknown(String)

    public enum TokenProblem: Equatable, Sendable {
        case invalid
        case expired
        case revoked
    }
}

public enum RecoveryAction: Sendable {
    case reauthenticate
    case retry(after: TimeInterval?)
    case refreshList
    case updateApp
    case checkConnection
    case openSettings
    case none
}

extension CloudflareAPIError {
    public var userMessage: LocalizedStringResource {
        switch self {
        case .unauthorized(.invalid):
            return LocalizedStringResource("error.unauthorized.invalid", defaultValue: "Your API token is invalid. Please create a new one.", bundle: .atURL(Bundle.module.bundleURL))
        case .unauthorized(.expired):
            return LocalizedStringResource("error.unauthorized.expired", defaultValue: "Your API token has expired. Please sign in again.", bundle: .atURL(Bundle.module.bundleURL))
        case .unauthorized(.revoked):
            return LocalizedStringResource("error.unauthorized.revoked", defaultValue: "Your API token was revoked. Please create a new one.", bundle: .atURL(Bundle.module.bundleURL))
        case .forbidden(let scope):
            if let scope {
                return LocalizedStringResource("error.forbidden.missingScope", defaultValue: "Your token is missing the required permission: \(scope).", bundle: .atURL(Bundle.module.bundleURL))
            }
            return LocalizedStringResource("error.forbidden.generic", defaultValue: "Your token lacks permissions for this action.", bundle: .atURL(Bundle.module.bundleURL))
        case .rateLimited(let retryAfter):
            if let retryAfter {
                return LocalizedStringResource("error.rateLimited.withRetry", defaultValue: "Rate limit reached. Retry in \(Int(retryAfter))s.", bundle: .atURL(Bundle.module.bundleURL))
            }
            return LocalizedStringResource("error.rateLimited.generic", defaultValue: "Rate limit reached. Please wait a moment.", bundle: .atURL(Bundle.module.bundleURL))
        case .notFound(let resource):
            return LocalizedStringResource("error.notFound", defaultValue: "\(resource) no longer exists.", bundle: .atURL(Bundle.module.bundleURL))
        case .networkUnavailable:
            return LocalizedStringResource("error.networkUnavailable", defaultValue: "No internet connection.", bundle: .atURL(Bundle.module.bundleURL))
        case .timeout:
            return LocalizedStringResource("error.timeout", defaultValue: "The request timed out.", bundle: .atURL(Bundle.module.bundleURL))
        case .certificatePinningFailed:
            return LocalizedStringResource("error.certPinning", defaultValue: "Secure connection failed. Update the app or check your network.", bundle: .atURL(Bundle.module.bundleURL))
        case .decoding:
            return LocalizedStringResource("error.decoding", defaultValue: "Cloudflare returned an unexpected response.", bundle: .atURL(Bundle.module.bundleURL))
        case .serverError(let status, _, let message):
            if let message, !message.isEmpty {
                return LocalizedStringResource(
                    "error.server.withMessage",
                    defaultValue: "Cloudflare: \(message) (HTTP \(status))",
                    bundle: .atURL(Bundle.module.bundleURL)
                )
            }
            return LocalizedStringResource("error.server", defaultValue: "Cloudflare server error (\(status)).", bundle: .atURL(Bundle.module.bundleURL))
        case .cancelled:
            return LocalizedStringResource("error.cancelled", defaultValue: "Action cancelled.", bundle: .atURL(Bundle.module.bundleURL))
        case .unknown:
            return LocalizedStringResource("error.unknown", defaultValue: "Something went wrong.", bundle: .atURL(Bundle.module.bundleURL))
        }
    }

    public var recoveryAction: RecoveryAction {
        switch self {
        case .unauthorized: return .reauthenticate
        case .forbidden: return .reauthenticate
        case .rateLimited(let retryAfter): return .retry(after: retryAfter)
        case .notFound: return .refreshList
        case .networkUnavailable: return .checkConnection
        case .timeout: return .retry(after: 2)
        case .certificatePinningFailed: return .updateApp
        case .decoding, .serverError, .cancelled, .unknown: return .none
        }
    }

    /// A low-cardinality, PII-free summary safe to log at `.public` privacy.
    /// Deliberately omits every server-supplied free-text field — the `message`
    /// of `serverError`, and the payloads of `decoding`/`unknown`/`notFound` —
    /// which can contain sensitive data (CWE-532). When you need those details,
    /// log the full `String(describing:)` at `.private` privacy instead.
    public var diagnosticCode: String {
        switch self {
        case .unauthorized(let problem): return "unauthorized(\(problem))"
        case .forbidden(let scope): return "forbidden(missingScope: \(scope != nil))"
        case .rateLimited: return "rateLimited"
        case .notFound: return "notFound"
        case .networkUnavailable: return "networkUnavailable"
        case .timeout: return "timeout"
        case .certificatePinningFailed: return "certificatePinningFailed"
        case .decoding: return "decoding"
        case .serverError(let status, let cfCode, _):
            return "serverError(status: \(status), cfCode: \(cfCode.map(String.init) ?? "nil"))"
        case .cancelled: return "cancelled"
        case .unknown: return "unknown"
        }
    }

    public var isRetriable: Bool {
        switch self {
        case .rateLimited, .timeout, .networkUnavailable: return true
        case .serverError(let status, _, _): return (500...599).contains(status)
        default: return false
        }
    }
}

extension CloudflareAPIError: LocalizedError {
    public var errorDescription: String? {
        String(localized: userMessage)
    }
}
