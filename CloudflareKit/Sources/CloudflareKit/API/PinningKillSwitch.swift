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
///  - Default is **ON**. Any network or parse error during `refresh()` leaves
///    the current cached value untouched.
///  - The value is cached in `UserDefaults` and read **synchronously** when a
///    session is built, so a flip takes effect on the *next* launch. That is an
///    accepted trade-off for a rare CA-rotation emergency — rebuilding live
///    sessions mid-flight is not worth the complexity.
///  - Threat model: `status.json` is served unpinned, so a MITM could force
///    `cert_pinning_enabled=false`. The downside is bounded — pinning degrades
///    to standard CA validation, *not* "trust all" — so an attacker still needs
///    a publicly-trusted certificate for `api.cloudflare.com`, i.e. the same
///    posture as any non-pinned app. This is the deliberate cost of having a
///    remote off-switch at all.
public final class PinningKillSwitch: @unchecked Sendable {
    public static let shared = PinningKillSwitch()

    public static let statusURL = URL(string: "https://flarepurge.com/status.json")!
    private static let defaultsKey = "com.colorvivo.flarepurge.certPinningEnabled"

    private let defaults: UserDefaults
    private let lock = NSLock()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Synchronous, cached. Defaults to `true` (pinning **ON**) when never set.
    public var pinningEnabled: Bool {
        lock.lock(); defer { lock.unlock() }
        return defaults.object(forKey: Self.defaultsKey) as? Bool ?? true
    }

    /// Fetches the remote status and caches it for the next session build.
    /// Never throws; any failure preserves the current cached value (fail-safe).
    /// Absence of the `cert_pinning_enabled` key = "no opinion" = keep pinning ON.
    public func refresh(url: URL = PinningKillSwitch.statusURL) async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        // Deliberately NOT pinned: pinning flarepurge.com would defeat the rescue.
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }

        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else { return }
            let status = try JSONDecoder().decode(RemoteStatus.self, from: data)
            guard let enabled = status.certPinningEnabled else { return }
            setCachedValue(enabled)
        } catch {
            // Fail safe: keep the current cached value.
        }
    }

    /// Persists the cached value behind the lock. Synchronous on purpose — never
    /// hold `NSLock` across an `await` (invalid in the Swift 6 language mode).
    func setCachedValue(_ enabled: Bool) {
        lock.lock(); defaults.set(enabled, forKey: Self.defaultsKey); lock.unlock()
    }

    struct RemoteStatus: Decodable {
        let certPinningEnabled: Bool?
        enum CodingKeys: String, CodingKey {
            case certPinningEnabled = "cert_pinning_enabled"
        }
    }
}
