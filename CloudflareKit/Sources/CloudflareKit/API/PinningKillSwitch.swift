import Foundation

/// Remote kill switch for certificate pinning (project decision #13).
///
/// `CertificatePinningDelegate` fails **closed**: if Cloudflare rotates to a CA
/// whose SPKI is not in `PinnedHosts.cloudflareAPI`, every installed copy would
/// be unable to reach `api.cloudflare.com` until an App Store update ships —
/// potentially 24-48h of a fully bricked install base. This switch is the
/// escape hatch.
///
/// At launch the app fetches `flarepurge.com/status.json` over **default,
/// unpinned TLS** (a *pinned* fetch could not rescue a bad-pin situation) and,
/// if it reports pinning disabled, subsequently-built `URLSession`s turn pinning
/// off and fall back to standard system-trust validation.
///
/// Design notes (fail-safe by construction):
///  - Default is **ON**. Any network, HTTP-status, size or parse error during
///    `refresh()` leaves the current cached value untouched.
///  - A response without the `cert_pinning_enabled` key means **ON**. Only an
///    explicit `false` turns pinning off.
///  - A `false` **expires**: it is stored together with the date it was last
///    confirmed, and pinning comes back ON once `disableTTL` (7 days) passes
///    without the server confirming `false` again. A single poisoned response
///    therefore cannot switch pinning off indefinitely.
///  - The response body is capped at `maxBodyBytes`; anything larger is ignored.
///  - The value is cached in `UserDefaults` and read **synchronously** when a
///    session is built, so a flip takes effect on the *next* launch. That is an
///    accepted trade-off for a rare CA-rotation emergency — rebuilding live
///    sessions mid-flight is not worth the complexity.
///
/// Threat model (security audit 2026-12, M-01): `status.json` is fetched with
/// normal system-trust TLS, so an attacker who holds a certificate the device
/// accepts for `flarepurge.com` (TLS-inspection proxy with an MDM-installed
/// root, a maliciously installed profile, a mis-issued certificate) could serve
/// `cert_pinning_enabled=false`. The result is the posture of an app without
/// pinning, not "trust all", and the expiry above bounds it to 7 days after the
/// attacker stops answering.
///
/// TODO(signed-pins): authenticate `status.json` with an Ed25519 signature and
/// an anti-rollback counter (`CryptoKit.Curve25519.Signing`, no dependencies),
/// as designed in `website/SIGNED-PINS-DESIGN.md` of the FlarePurge monorepo.
/// It is a cross-platform workstream (Apple, Android, Windows) and needs the
/// production key pair, so it is tracked separately.
public final class PinningKillSwitch: @unchecked Sendable {
    public static let shared = PinningKillSwitch()

    public static let statusURL = URL(string: "https://flarepurge.com/status.json")!

    /// How long an explicit `false` stays in force without being reconfirmed.
    public static let disableTTL: TimeInterval = 7 * 24 * 60 * 60

    /// Upper bound for the `status.json` body. The real file is a few hundred bytes.
    public static let maxBodyBytes = 16 * 1024

    static let enabledKey = "com.colorvivo.flarepurge.certPinningEnabled"
    static let disabledAtKey = "com.colorvivo.flarepurge.certPinningDisabledAt"

    /// Fetches the status document. Must return the body (already size-capped)
    /// and the response, or throw.
    public typealias Fetcher = @Sendable (URL) async throws -> (Data, URLResponse)

    private let defaults: UserDefaults
    private let now: @Sendable () -> Date
    private let fetcher: Fetcher
    private let lock = NSLock()

    init(
        defaults: UserDefaults = .standard,
        now: @escaping @Sendable () -> Date = { Date() },
        fetcher: Fetcher? = nil
    ) {
        self.defaults = defaults
        self.now = now
        self.fetcher = fetcher ?? Self.makeDefaultFetcher()
    }

    /// Synchronous, cached. `true` (pinning **ON**) unless the server explicitly
    /// said `false` within the last `disableTTL`.
    public var pinningEnabled: Bool {
        lock.lock(); defer { lock.unlock() }
        guard let stored = defaults.object(forKey: Self.enabledKey) as? Bool, stored == false else {
            return true
        }
        // A `false` without a confirmation date (written by versions before the
        // expiry existed) is treated as expired.
        guard let disabledAt = defaults.object(forKey: Self.disabledAtKey) as? Date else {
            return true
        }
        let age = now().timeIntervalSince(disabledAt)
        // A date in the future (clock moved back) is also not trusted.
        return !(age >= 0 && age < Self.disableTTL)
    }

    /// Fetches the remote status and caches it for the next session build.
    /// Never throws; any failure preserves the current cached value (fail-safe).
    public func refresh(url: URL = PinningKillSwitch.statusURL) async {
        do {
            let (data, response) = try await fetcher(url)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  data.count <= Self.maxBodyBytes else { return }
            let status = try JSONDecoder().decode(RemoteStatus.self, from: data)
            // Absent key = no opinion = pinning ON.
            setCachedValue(status.certPinningEnabled ?? true)
        } catch {
            // Fail safe: keep the current cached value.
        }
    }

    /// Persists the cached value behind the lock. Synchronous on purpose — never
    /// hold `NSLock` across an `await` (invalid in the Swift 6 language mode).
    func setCachedValue(_ enabled: Bool) {
        lock.lock(); defer { lock.unlock() }
        defaults.set(enabled, forKey: Self.enabledKey)
        if enabled {
            defaults.removeObject(forKey: Self.disabledAtKey)
        } else {
            defaults.set(now(), forKey: Self.disabledAtKey)
        }
    }

    struct RemoteStatus: Decodable {
        let certPinningEnabled: Bool?
        enum CodingKeys: String, CodingKey {
            case certPinningEnabled = "cert_pinning_enabled"
        }
    }

    enum FetchError: Error {
        case bodyTooLarge
    }

    /// Default fetcher: ephemeral, **unpinned** session (pinning flarepurge.com
    /// would defeat the rescue), 10 s timeout, body streamed and capped at
    /// `maxBodyBytes` so an oversized response is never fully buffered.
    static func makeDefaultFetcher(
        configuration: URLSessionConfiguration = .ephemeral,
        maxBytes: Int = PinningKillSwitch.maxBodyBytes
    ) -> Fetcher {
        { url in
            let config = (configuration.copy() as? URLSessionConfiguration) ?? .ephemeral
            config.timeoutIntervalForRequest = 10
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            config.httpAdditionalHeaders = ["User-Agent": APIClient.userAgent]
            let session = URLSession(configuration: config)
            defer { session.invalidateAndCancel() }

            let (bytes, response) = try await session.bytes(from: url)
            if response.expectedContentLength > Int64(maxBytes) {
                throw FetchError.bodyTooLarge
            }
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count > maxBytes {
                    throw FetchError.bodyTooLarge
                }
            }
            return (data, response)
        }
    }
}
