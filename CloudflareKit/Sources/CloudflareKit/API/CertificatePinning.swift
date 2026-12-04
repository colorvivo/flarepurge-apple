import Foundation
import CryptoKit

/// Thread-safety: the only mutable state is `trustRejections`, guarded by
/// `lock`; everything else is immutable.
public final class CertificatePinningDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    public struct PinnedHosts: Sendable {
        public let hostToSPKIHashes: [String: Set<String>]

        public init(hostToSPKIHashes: [String: Set<String>]) {
            self.hostToSPKIHashes = hostToSPKIHashes
        }

        public static let cloudflareAPI = PinnedHosts(hostToSPKIHashes: [
            // SHA256(SubjectPublicKeyInfo) of intermediate CAs that sign
            // api.cloudflare.com. Extracted 2026-04-18 via
            // `scripts/extract_spki_hashes.sh api.cloudflare.com`.
            //
            // Rotation policy: these intermediates are Google Trust Services
            // certificates valid through Feb 2029 (WE1/WR1) and Jan 2028 (GTS
            // Root R4). They must be refreshed before expiry and whenever
            // Cloudflare publicly announces a CA migration. `ci_scripts/
            // ci_post_clone.sh` runs `scripts/extract_spki_hashes.sh` on every
            // Xcode Cloud build and FAILS the build if the live chain's SPKI is
            // not in this set. If a rotation slips past that check anyway,
            // `PinningKillSwitch` (decision #13) can disable pinning remotely
            // via flarepurge.com/status.json without an App Store update.
            //
            // We pin at the *intermediate* level (not leaf) because leaves
            // rotate every ~90 days. We keep 3 pins to tolerate Cloudflare
            // alternating between ECDSA (WE1) and RSA (WR1) chains and to
            // survive an unexpected switch to the root.
            "api.cloudflare.com": [
                // Google Trust Services — WE1 (ECDSA intermediate, primary).
                "kIdp6NNEd8wsugYyyIYFsi1ylMCED3hZbSR8ZFsa/A4=",
                // Google Trust Services — WR1 (RSA intermediate, alternate).
                "yDu9og255NN5GEf+Bwa9rTrqFQ0EydZ0r1FCh9TdAW4=",
                // GTS Root R4 (ECDSA root, final safety net).
                "mEflZT5enoR1FuXLgYYGqnVEoZvmf9c2bVBpiOjYQ0c="
            ]
        ])
    }

    private let pinnedHosts: PinnedHosts
    private let enabled: Bool
    private let lock = NSLock()
    private var trustRejections = 0

    /// Monotonic count of server-trust challenges this delegate rejected
    /// (system trust failure or pin mismatch). `APIClient` compares it before
    /// and after a request to tell a pinning rejection (surfaced by URLSession
    /// as `URLError.cancelled`) from a real cancellation.
    public var trustRejectionCount: Int {
        lock.lock(); defer { lock.unlock() }
        return trustRejections
    }

    func recordTrustRejection() {
        lock.lock(); trustRejections += 1; lock.unlock()
    }

    /// Whether `enabled` pinning governs this session — exposed so the UI can
    /// warn when the kill switch turned it off.
    public var isPinningEnabled: Bool { enabled }

    public init(pinnedHosts: PinnedHosts = .cloudflareAPI, enabled: Bool = true) {
        self.pinnedHosts = pinnedHosts
        self.enabled = enabled
    }

    public func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard
            challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
            let serverTrust = challenge.protectionSpace.serverTrust
        else {
            completionHandler(.performDefaultHandling, nil)
            return
        }

        let host = challenge.protectionSpace.host

        // Applicability fast-path: if pinning does not govern this host, defer
        // to system trust without doing any of the SecTrust work below.
        guard enabled, pinnedHosts.hostToSPKIHashes[host] != nil else {
            completionHandler(.performDefaultHandling, nil)
            return
        }

        // Trust must chain to a system-trusted anchor regardless of pinning.
        var error: CFError?
        guard SecTrustEvaluateWithError(serverTrust, &error),
              let chain = SecTrustCopyCertificateChain(serverTrust) as? [SecCertificate]
        else {
            recordTrustRejection()
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }

        let chainHashes = chain.compactMap(Self.spkiSHA256(of:))

        switch disposition(for: verdict(host: host, chainSPKIHashes: chainHashes)) {
        case .useCredential:
            completionHandler(.useCredential, URLCredential(trust: serverTrust))
        case let other:
            completionHandler(other, nil)
        }
    }

    /// Maps a verdict to the challenge disposition, recording rejections so a
    /// pin mismatch can be reported as `.certificatePinningFailed`.
    func disposition(for verdict: PinningVerdict) -> URLSession.AuthChallengeDisposition {
        switch verdict {
        case .pinnedMatch:
            return .useCredential
        case .pinnedMismatch:
            recordTrustRejection()
            return .cancelAuthenticationChallenge
        case .notApplicable:
            // Unreachable from the challenge handler given its guard; fail
            // safe to default handling.
            return .performDefaultHandling
        }
    }

    /// Refuses redirects that leave the original host (security audit
    /// 2026-12, I-04). Pinning is keyed by host, so following a redirect to
    /// another host would send the request — and its `Authorization` header —
    /// somewhere pinning does not govern. Refusing returns the 3xx response
    /// itself to the caller, which `APIClient` maps to an error.
    public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(Self.allowedRedirect(from: task.originalRequest?.url ?? response.url, to: request))
    }

    /// Pure redirect policy: same scheme (https) and same host only.
    static func allowedRedirect(from originalURL: URL?, to request: URLRequest) -> URLRequest? {
        guard let originalHost = originalURL?.host?.lowercased(),
              let newURL = request.url,
              newURL.scheme?.lowercased() == "https",
              newURL.host?.lowercased() == originalHost
        else {
            return nil
        }
        return request
    }

    /// The pinning decision for a host, given the SPKI hashes present in its
    /// (already trust-validated) certificate chain.
    enum PinningVerdict: Equatable {
        /// Pinning does not govern this host — defer to system trust.
        case notApplicable
        /// Pinning governs this host and a pinned SPKI was found in the chain.
        case pinnedMatch
        /// Pinning governs this host but no pinned SPKI was found — reject.
        case pinnedMismatch
    }

    /// Pure, synchronous pinning verdict, deliberately isolated from the
    /// `SecTrust` machinery (which cannot be fabricated in a unit test without
    /// a live TLS handshake). This is the branch a reviewer flagged as
    /// untested: inverting the match test below now fails
    /// `CertificatePinningTests.test_verdict_*`.
    func verdict(host: String, chainSPKIHashes: [String]) -> PinningVerdict {
        guard enabled, let expectedHashes = pinnedHosts.hostToSPKIHashes[host] else {
            return .notApplicable
        }
        return chainSPKIHashes.contains(where: expectedHashes.contains) ? .pinnedMatch : .pinnedMismatch
    }

    /// Computes `SHA256(SubjectPublicKeyInfo)` of a certificate's public key,
    /// returning the digest as base64. The value matches exactly what you
    /// get from:
    ///
    ///     openssl x509 -pubkey -noout | openssl pkey -pubin -outform DER \
    ///       | openssl dgst -sha256 -binary | base64
    ///
    /// The subtlety `SecKeyCopyExternalRepresentation` returns the raw key
    /// material (for EC: `0x04 || X || Y`; for RSA: the `RSAPublicKey`
    /// SEQUENCE) — NOT the full `SubjectPublicKeyInfo`. To produce the same
    /// digest as openssl (the one we pin against) we prepend the canonical
    /// ASN.1 SPKI header matching the key's algorithm+size before hashing.
    /// See RFC 5480 (EC) and RFC 8017 (RSA).
    static func spkiSHA256(of certificate: SecCertificate) -> String? {
        guard
            let publicKey = SecCertificateCopyKey(certificate),
            let rawKey = SecKeyCopyExternalRepresentation(publicKey, nil) as Data?,
            let header = asn1SPKIHeader(for: publicKey)
        else {
            return nil
        }
        let hash = SHA256.hash(data: header + rawKey)
        return Data(hash).base64EncodedString()
    }

    /// Returns the ASN.1 DER `SubjectPublicKeyInfo` prefix to prepend to
    /// `SecKeyCopyExternalRepresentation`'s output. Returns nil for
    /// unsupported key shapes — we only ship the ones Cloudflare's chain
    /// actually uses (EC P-256, EC P-384, RSA 2048, RSA 4096).
    private static func asn1SPKIHeader(for key: SecKey) -> Data? {
        guard let attrs = SecKeyCopyAttributes(key) as? [String: Any],
              let keyType = attrs[kSecAttrKeyType as String] as? String,
              let keySize = attrs[kSecAttrKeySizeInBits as String] as? Int
        else {
            return nil
        }

        let rsa = kSecAttrKeyTypeRSA as String
        let ec = kSecAttrKeyTypeECSECPrimeRandom as String

        switch (keyType, keySize) {
        case (rsa, 2048):
            return Data([
                0x30, 0x82, 0x01, 0x22, 0x30, 0x0D, 0x06, 0x09,
                0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01,
                0x01, 0x05, 0x00, 0x03, 0x82, 0x01, 0x0F, 0x00
            ])
        case (rsa, 4096):
            return Data([
                0x30, 0x82, 0x02, 0x22, 0x30, 0x0D, 0x06, 0x09,
                0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01,
                0x01, 0x05, 0x00, 0x03, 0x82, 0x02, 0x0F, 0x00
            ])
        case (ec, 256):
            return Data([
                0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2A, 0x86,
                0x48, 0xCE, 0x3D, 0x02, 0x01, 0x06, 0x08, 0x2A,
                0x86, 0x48, 0xCE, 0x3D, 0x03, 0x01, 0x07, 0x03,
                0x42, 0x00
            ])
        case (ec, 384):
            return Data([
                0x30, 0x76, 0x30, 0x10, 0x06, 0x07, 0x2A, 0x86,
                0x48, 0xCE, 0x3D, 0x02, 0x01, 0x06, 0x05, 0x2B,
                0x81, 0x04, 0x00, 0x22, 0x03, 0x62, 0x00
            ])
        default:
            return nil
        }
    }
}
