import Foundation
import OSLog
import CloudflareKit

/// Central error-presentation helper. Guarantees that user-facing error strings
/// never leak low-level detail (URLs, hostnames, socket state, JSON paths...)
/// while the full context is captured in OSLog for post-hoc debugging.
///
/// `operation` is a short static tag like `"zones.load"` that identifies the
/// call site in log output. Keep it lowercase, dot-separated.
enum ErrorDisplay {
    private static let logger = Logger(subsystem: Constants.App.bundleID, category: "errors")

    /// Logs `error` and returns a safe, localized user-facing message.
    static func userMessage(for error: Error, operation: StaticString) -> String {
        log(error, operation: operation)
        return message(for: error)
    }

    /// The localized user-facing message, without logging (for callers that
    /// store it, like the purge history; the purging screen logs it).
    static func message(for error: Error) -> String {
        if let cfError = error as? CloudflareAPIError {
            return String(localized: cfError.userMessage)
        }
        return String(localized: "error.unknown", defaultValue: "Something went wrong.")
    }

    /// Logs `error` without producing a UI message. Use when the UI already
    /// has a typed-error path and only needs the detail persisted to OSLog.
    static func log(_ error: Error, operation: StaticString) {
        if let cfError = error as? CloudflareAPIError {
            // Public: only the low-cardinality, PII-free code. Private: the full
            // description, which may embed server-supplied free text (CWE-532).
            logger.error("\(operation, privacy: .public) failed: \(cfError.diagnosticCode, privacy: .public) — \(String(describing: cfError), privacy: .private)")
        } else {
            logger.error("\(operation, privacy: .public) unexpected: \(error.localizedDescription, privacy: .private)")
        }
    }
}
