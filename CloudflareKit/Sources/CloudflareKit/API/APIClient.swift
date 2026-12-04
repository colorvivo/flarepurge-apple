import Foundation

public protocol APIClientProtocol: Sendable {
    func get<T: Decodable & Sendable>(_ path: String, queryItems: [URLQueryItem]) async throws -> APIResponse<T>
    func post<Body: Encodable & Sendable, T: Decodable & Sendable>(_ path: String, body: Body) async throws -> APIResponse<T>
    /// Sends a JSON body as a `POST` to `path` and returns the raw body of a
    /// `2xx` response, without decoding it. Errors are mapped exactly like
    /// `post` (`CloudflareAPIError`). With `retryingRateLimits == false` a
    /// `429` is thrown at once instead of being retried, so the caller can
    /// show the wait itself.
    func postData(_ path: String, json body: Data, retryingRateLimits: Bool) async throws -> Data
    /// Sends a `GET` to `path` and returns the raw body of a `2xx` response,
    /// without decoding it. Errors and rate limits behave as in `postData`.
    func getData(_ path: String, queryItems: [URLQueryItem], retryingRateLimits: Bool) async throws -> Data
}

extension APIClientProtocol {
    /// Clients that do not support raw requests (test doubles) report it as
    /// an error instead of failing to compile.
    public func postData(_ path: String, json body: Data, retryingRateLimits: Bool) async throws -> Data {
        throw CloudflareAPIError.unknown("Raw requests are not supported by this client")
    }

    public func getData(_ path: String, queryItems: [URLQueryItem], retryingRateLimits: Bool) async throws -> Data {
        throw CloudflareAPIError.unknown("Raw requests are not supported by this client")
    }
}

public final class APIClient: APIClientProtocol {
    public struct Configuration: Sendable {
        public let session: URLSession
        public let rateLimiter: RateLimiter
        public let tokenProvider: @Sendable () async -> String?

        public init(
            session: URLSession,
            rateLimiter: RateLimiter = RateLimiter(),
            tokenProvider: @Sendable @escaping () async -> String?
        ) {
            self.session = session
            self.rateLimiter = rateLimiter
            self.tokenProvider = tokenProvider
        }
    }

    private let config: Configuration
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    public init(config: Configuration) {
        self.config = config
        self.decoder = JSONDecoder()
        self.encoder = JSONEncoder()
    }

    /// `FlarePurge/<marketing version> (Apple)`, taken from the host app's
    /// `CFBundleShortVersionString` so Cloudflare-side logs show the real build.
    public static let userAgent: String = {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return "FlarePurge/\(version ?? "unknown") (Apple)"
    }()

    public static func makeDefault(tokenProvider: @Sendable @escaping () async -> String?) -> APIClient {
        let session = makeSession()
        return APIClient(config: Configuration(session: session, tokenProvider: tokenProvider))
    }

    /// Build a URLSession configured exactly like `makeDefault` — with the cert-pinning
    /// delegate wired up. Use this everywhere the app needs a one-off APIClient (e.g.
    /// during the onboarding wizard) so that pinning behavior is identical across
    /// every codepath that hits Cloudflare.
    ///
    /// `pinningEnabled` defaults to the cached remote kill switch
    /// (`PinningKillSwitch`, decision #13) so an emergency CA-rotation can disable
    /// pinning without an App Store update. The value is read synchronously here,
    /// so a flip takes effect on the next launch.
    public static func makeSession(pinningEnabled: Bool = PinningKillSwitch.shared.pinningEnabled) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        configuration.waitsForConnectivity = false
        configuration.httpAdditionalHeaders = [
            "User-Agent": userAgent,
            "Accept": "application/json"
        ]
        let delegate = CertificatePinningDelegate(enabled: pinningEnabled)
        return URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }

    public func get<T: Decodable & Sendable>(_ path: String, queryItems: [URLQueryItem] = []) async throws -> APIResponse<T> {
        try await perform(method: "GET", path: path, queryItems: queryItems, body: Optional<Data>.none)
    }

    public func post<Body: Encodable & Sendable, T: Decodable & Sendable>(_ path: String, body: Body) async throws -> APIResponse<T> {
        let data = try encoder.encode(body)
        return try await perform(method: "POST", path: path, queryItems: [], body: data)
    }

    public func postData(_ path: String, json body: Data, retryingRateLimits: Bool) async throws -> Data {
        try await performRaw(method: "POST", path: path, queryItems: [], body: body,
                             retryingRateLimits: retryingRateLimits)
    }

    public func getData(_ path: String, queryItems: [URLQueryItem] = [], retryingRateLimits: Bool) async throws -> Data {
        try await performRaw(method: "GET", path: path, queryItems: queryItems, body: nil,
                             retryingRateLimits: retryingRateLimits)
    }

    private func perform<T: Decodable & Sendable>(
        method: String,
        path: String,
        queryItems: [URLQueryItem],
        body: Data?
    ) async throws -> APIResponse<T> {
        let data = try await performRaw(method: method, path: path, queryItems: queryItems, body: body,
                                        retryingRateLimits: true)
        do {
            return try decoder.decode(APIResponse<T>.self, from: data)
        } catch {
            throw CloudflareAPIError.decoding(error.localizedDescription)
        }
    }

    private func performRaw(
        method: String,
        path: String,
        queryItems: [URLQueryItem],
        body: Data?,
        retryingRateLimits: Bool
    ) async throws -> Data {
        var attempt = 0
        while true {
            do {
                return try await singleRequest(method: method, path: path, queryItems: queryItems, body: body)
            } catch let error as CloudflareAPIError {
                if case .rateLimited = error, !retryingRateLimits { throw error }
                if await config.rateLimiter.shouldRetry(attempt: attempt, error: error) {
                    let retryAfter: TimeInterval?
                    if case .rateLimited(let seconds) = error { retryAfter = seconds } else { retryAfter = nil }
                    let delay = await config.rateLimiter.backoffDelay(attempt: attempt, retryAfter: retryAfter)
                    try await Task.sleep(for: .seconds(delay))
                    attempt += 1
                    continue
                }
                throw error
            }
        }
    }

    /// One attempt. Returns the body of a `2xx` response; anything else is
    /// thrown as a `CloudflareAPIError`.
    private func singleRequest(
        method: String,
        path: String,
        queryItems: [URLQueryItem],
        body: Data?
    ) async throws -> Data {
        var request = URLRequest(url: Endpoints.url(path, queryItems: queryItems))
        request.httpMethod = method
        request.httpBody = body
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let token = await config.tokenProvider() {
            // A token that is not valid header text is never sent (it would
            // only come back as "Invalid request headers"): Cloudflare would
            // reject it anyway, so report it as an invalid token.
            guard APITokenFormat.isValid(token) else {
                throw CloudflareAPIError.unauthorized(.invalid)
            }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let data: Data
        let response: URLResponse
        let pinningDelegate = config.session.delegate as? CertificatePinningDelegate
        let rejectionsBefore = pinningDelegate?.trustRejectionCount ?? 0
        do {
            (data, response) = try await config.session.data(for: request)
        } catch let urlError as URLError {
            // A pin mismatch ends in `cancelAuthenticationChallenge`, which
            // URLSession reports as `URLError.cancelled` (-999) — the same code
            // as a real cancellation. Tell them apart (security audit 2026-12,
            // B-01): if the Swift task was not cancelled and the pinning
            // delegate rejected a server trust while this request was in
            // flight, it is a pinning failure, not "Action cancelled".
            if urlError.code == .cancelled,
               !Task.isCancelled,
               let pinningDelegate,
               pinningDelegate.trustRejectionCount > rejectionsBefore {
                throw CloudflareAPIError.certificatePinningFailed
            }
            throw Self.mapURLError(urlError)
        } catch is CancellationError {
            throw CloudflareAPIError.cancelled
        } catch {
            throw CloudflareAPIError.unknown(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw CloudflareAPIError.unknown("Non-HTTP response")
        }

        switch http.statusCode {
        case 200...299:
            return data
        case 401:
            // A 401 never means "expired": Cloudflare answers a revoked,
            // deleted or mistyped token with 1000 on `/user/tokens/verify`
            // and 10000 ("Authentication error") on purge, so every 401 gets
            // the same invalid-token message on every screen.
            throw CloudflareAPIError.unauthorized(.invalid)
        case 403:
            throw Self.forbiddenError(data: data)
        case 404:
            throw CloudflareAPIError.notFound(resource: path)
        case 429:
            throw CloudflareAPIError.rateLimited(retryAfter: Self.retryAfter(in: http))
        default:
            let (cfCode, message) = Self.parseCloudflareError(data: data)
            // Error 1134 is the purge rate limit ("Rate limit reached"),
            // whatever the status code it comes with.
            if cfCode == PurgeRateLimit.rateLimitErrorCode {
                throw CloudflareAPIError.rateLimited(retryAfter: Self.retryAfter(in: http))
            }
            throw CloudflareAPIError.serverError(statusCode: http.statusCode, cfCode: cfCode, message: message)
        }
    }

    /// Seconds to wait, from `Retry-After` (seconds) or, failing that, the
    /// `t=` / `reset=` parameter of a `Ratelimit` header. `nil` when the
    /// answer says neither (the caller picks a default).
    static func retryAfter(in response: HTTPURLResponse) -> TimeInterval? {
        if let raw = response.value(forHTTPHeaderField: "Retry-After")?.trimmingCharacters(in: .whitespaces),
           let seconds = TimeInterval(raw), seconds >= 0 {
            return seconds
        }
        guard let header = response.value(forHTTPHeaderField: "Ratelimit") else { return nil }
        for part in header.split(whereSeparator: { $0 == ";" || $0 == "," }) {
            let pair = part.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard pair.count == 2, pair[0] == "t" || pair[0] == "reset",
                  let seconds = TimeInterval(pair[1]), seconds >= 0 else { continue }
            return seconds
        }
        return nil
    }

    private static func mapURLError(_ error: URLError) -> CloudflareAPIError {
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
            return .networkUnavailable
        case .timedOut:
            return .timeout
        case .cancelled:
            return .cancelled
        case .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot, .clientCertificateRejected:
            return .certificatePinningFailed
        default:
            return .unknown(error.localizedDescription)
        }
    }

    /// Cloudflare answers a `403` both for a token that lacks a permission
    /// and for a token that is no longer valid (revoked, deleted or mistyped):
    /// code 9109 comes with "Unauthorized to access requested resource" in
    /// the first case and "Invalid access token" in the second. Only the
    /// message tells them apart, so a `403` whose message says the token is
    /// invalid is reported like the `401` of `/user/tokens/verify` (code 1000,
    /// "Invalid API Token"), and the user is asked for a new token instead of
    /// a permission.
    static func forbiddenError(data: Data) -> CloudflareAPIError {
        guard let payload = try? JSONDecoder().decode(ErrorEnvelope.self, from: data),
              let first = payload.errors.first else {
            return .forbidden(missingScope: nil)
        }
        if payload.errors.contains(where: { isInvalidTokenMessage($0.message) || $0.code == 1000 }) {
            return .unauthorized(.invalid)
        }
        // 9109 never names the permission ("Unauthorized to access requested
        // resource"): show the generic permission message rather than
        // presenting that sentence as a permission name.
        if first.code == 9109 { return .forbidden(missingScope: nil) }
        return .forbidden(missingScope: first.message)
    }

    private static func isInvalidTokenMessage(_ message: String) -> Bool {
        let lowered = message.lowercased()
        return lowered.contains("invalid access token")
            || lowered.contains("invalid api token")
            || lowered.contains("invalid token")
    }

    private static func parseCloudflareError(data: Data) -> (Int?, String?) {
        guard let payload = try? JSONDecoder().decode(ErrorEnvelope.self, from: data) else {
            return (nil, nil)
        }
        return (payload.errors.first?.code, payload.errors.first?.message)
    }

    private struct ErrorEnvelope: Decodable {
        let errors: [APIError]
    }
}
