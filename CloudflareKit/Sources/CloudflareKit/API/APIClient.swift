import Foundation

public protocol APIClientProtocol: Sendable {
    func get<T: Decodable & Sendable>(_ path: String, queryItems: [URLQueryItem]) async throws -> APIResponse<T>
    func post<Body: Encodable & Sendable, T: Decodable & Sendable>(_ path: String, body: Body) async throws -> APIResponse<T>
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
            "User-Agent": "FlarePurge/1.0 (Apple)",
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

    private func perform<T: Decodable & Sendable>(
        method: String,
        path: String,
        queryItems: [URLQueryItem],
        body: Data?
    ) async throws -> APIResponse<T> {
        var attempt = 0
        while true {
            do {
                return try await singleRequest(method: method, path: path, queryItems: queryItems, body: body)
            } catch let error as CloudflareAPIError {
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

    private func singleRequest<T: Decodable & Sendable>(
        method: String,
        path: String,
        queryItems: [URLQueryItem],
        body: Data?
    ) async throws -> APIResponse<T> {
        var request = URLRequest(url: Endpoints.url(path, queryItems: queryItems))
        request.httpMethod = method
        request.httpBody = body
        if body != nil {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let token = await config.tokenProvider() {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await config.session.data(for: request)
        } catch let urlError as URLError {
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
            do {
                return try decoder.decode(APIResponse<T>.self, from: data)
            } catch {
                throw CloudflareAPIError.decoding(error.localizedDescription)
            }
        case 401:
            throw CloudflareAPIError.unauthorized(Self.parseTokenProblem(data: data))
        case 403:
            throw CloudflareAPIError.forbidden(missingScope: Self.parseMissingScope(data: data))
        case 404:
            throw CloudflareAPIError.notFound(resource: path)
        case 429:
            let retryAfter = http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
            throw CloudflareAPIError.rateLimited(retryAfter: retryAfter)
        case 500...599:
            let (cfCode, message) = Self.parseCloudflareError(data: data)
            throw CloudflareAPIError.serverError(statusCode: http.statusCode, cfCode: cfCode, message: message)
        default:
            let (cfCode, message) = Self.parseCloudflareError(data: data)
            throw CloudflareAPIError.serverError(statusCode: http.statusCode, cfCode: cfCode, message: message)
        }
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

    private static func parseTokenProblem(data: Data) -> CloudflareAPIError.TokenProblem {
        guard let payload = try? JSONDecoder().decode(ErrorEnvelope.self, from: data) else {
            return .invalid
        }
        let codes = payload.errors.map(\.code)
        if codes.contains(10001) || codes.contains(6003) { return .invalid }
        if codes.contains(10000) { return .expired }
        return .invalid
    }

    private static func parseMissingScope(data: Data) -> String? {
        guard let payload = try? JSONDecoder().decode(ErrorEnvelope.self, from: data) else { return nil }
        return payload.errors.first?.message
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
