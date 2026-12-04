import Foundation

/// Local check of a pasted API token, before anything is sent.
///
/// A token travels in the `Authorization: Bearer <token>` header, whose
/// syntax (RFC 6750 §2.1, `b64token`) allows only ASCII letters, digits and
/// `- . _ ~ + /`, optionally followed by `=`. Cloudflare's tokens use a
/// subset of that. Anything else (a space inside, a letter typed with a
/// non-Latin keyboard) used to reach Cloudflare and come back as
/// "Invalid request headers (HTTP 400)"; now it is caught here with a clear
/// message and never leaves the device (QA 1.8, 2026-12-04).
public enum APITokenFormat {
    public enum Problem: Error, Equatable, Sendable {
        /// Nothing left after trimming.
        case empty
        /// Spaces inside, non-ASCII letters or symbols a token never has.
        case invalidCharacters
    }

    /// Characters trimmed from both ends: whitespace, line breaks and the
    /// invisible marks that copying from web pages or notes can add.
    private static let trimmed = CharacterSet.whitespacesAndNewlines
        .union(CharacterSet(charactersIn: "\u{200B}\u{200C}\u{200D}\u{2060}\u{FEFF}"))

    /// The token without surrounding whitespace, or why it cannot be one.
    public static func normalize(_ raw: String) -> Result<String, Problem> {
        let token = raw.trimmingCharacters(in: trimmed)
        guard !token.isEmpty else { return .failure(.empty) }
        return isValid(token) ? .success(token) : .failure(.invalidCharacters)
    }

    /// `true` when `token` can be sent as a bearer token as is.
    public static func isValid(_ token: String) -> Bool {
        let scalars = Array(token.unicodeScalars)
        // Trailing "=" padding is allowed, but not a token made only of it.
        let body = scalars.reversed().drop(while: { $0 == "=" }).reversed()
        guard !body.isEmpty else { return false }
        return body.allSatisfy { scalar in
            switch scalar {
            case "a"..."z", "A"..."Z", "0"..."9", "-", ".", "_", "~", "+", "/": return true
            default: return false
            }
        }
    }
}

extension APITokenFormat.Problem {
    public var userMessage: LocalizedStringResource {
        switch self {
        case .empty:
            return LocalizedStringResource("token.format.empty", defaultValue: "Paste your Cloudflare API token.", bundle: .atURL(Bundle.module.bundleURL))
        case .invalidCharacters:
            return LocalizedStringResource("token.format.invalidCharacters", defaultValue: "That is not a Cloudflare API token: a token only has Latin letters, digits and symbols such as - or _, with no spaces. Copy it again from Cloudflare and paste it here.", bundle: .atURL(Bundle.module.bundleURL))
        }
    }
}

extension APITokenFormat.Problem: LocalizedError {
    public var errorDescription: String? {
        String(localized: userMessage)
    }
}
