import XCTest
@testable import CloudflareKit

final class CertificatePinningTests: XCTestCase {
    func test_disabledPinning_performsDefaultHandling() {
        let delegate = CertificatePinningDelegate(
            pinnedHosts: .init(hostToSPKIHashes: ["api.cloudflare.com": ["abc"]]),
            enabled: false
        )
        let exp = expectation(description: "challenge")
        let session = URLSession.shared
        let challenge = makeChallenge(host: "api.cloudflare.com")
        delegate.urlSession(session, didReceive: challenge) { disposition, _ in
            XCTAssertEqual(disposition, .performDefaultHandling)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1)
    }

    func test_unknownHost_performsDefaultHandling() {
        let delegate = CertificatePinningDelegate(
            pinnedHosts: .init(hostToSPKIHashes: ["api.cloudflare.com": ["abc"]]),
            enabled: true
        )
        let exp = expectation(description: "challenge")
        let session = URLSession.shared
        let challenge = makeChallenge(host: "example.org")
        delegate.urlSession(session, didReceive: challenge) { disposition, _ in
            // Unknown host is delegated to system CA validation — expected.
            XCTAssertEqual(disposition, .performDefaultHandling)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1)
    }

    func test_cloudflareAPI_pinnedHashes_areWellFormedBase64SHA256() {
        // Guards against someone accidentally corrupting the hardcoded pin
        // set (typos, stray spaces, wrong encoding). Every value must decode
        // to exactly 32 bytes (SHA-256 digest length).
        let pins = CertificatePinningDelegate.PinnedHosts.cloudflareAPI
            .hostToSPKIHashes["api.cloudflare.com"] ?? []
        XCTAssertGreaterThanOrEqual(pins.count, 2, "Need at least a primary + backup SPKI")
        for pin in pins {
            guard let decoded = Data(base64Encoded: pin) else {
                XCTFail("SPKI hash is not valid base64: \(pin)")
                continue
            }
            XCTAssertEqual(decoded.count, 32, "SHA-256 digest must be 32 bytes; got \(decoded.count) for \(pin)")
        }
    }

    func test_cloudflareAPI_doesNotPinPlaceholders() {
        // Regression guard against the original "placeholder_*" strings
        // leaking back in after a careless refactor.
        let pins = CertificatePinningDelegate.PinnedHosts.cloudflareAPI
            .hostToSPKIHashes["api.cloudflare.com"] ?? []
        for pin in pins {
            XCTAssertFalse(pin.contains("placeholder"), "Placeholder pin leaked: \(pin)")
        }
    }

    func test_liveCloudflareHandshake_succeedsWithCurrentPins() throws {
        // Opt-in: this is the only test that hits the real network. Run
        // whenever SPKI hashes are updated, via:
        //     FLAREPURGE_LIVE_PIN_TEST=1 swift test --filter test_liveCloudflareHandshake
        // If Cloudflare rotates to a CA we don't pin, this test starts
        // failing — that's the signal to run scripts/extract_spki_hashes.sh
        // and update CertificatePinning.swift.
        try XCTSkipUnless(ProcessInfo.processInfo.environment["FLAREPURGE_LIVE_PIN_TEST"] == "1")

        let exp = expectation(description: "network")
        let session = APIClient.makeSession()
        var request = URLRequest(url: URL(string: "https://api.cloudflare.com/client/v4/user/tokens/verify")!)
        request.setValue("Bearer flarepurge_live_pin_smoke", forHTTPHeaderField: "Authorization")

        session.dataTask(with: request) { _, response, error in
            defer { exp.fulfill() }
            if let error = error as? URLError {
                XCTFail("TLS handshake failed (\(error.code.rawValue) \(error.localizedDescription)). If the code is -1202/-1200-series, cert pinning rejected the chain — refresh SPKIs via scripts/extract_spki_hashes.sh.")
                return
            } else if let error {
                XCTFail("Unexpected network error: \(error)")
                return
            }
            guard let http = response as? HTTPURLResponse else {
                XCTFail("Non-HTTP response")
                return
            }
            // Expected: Cloudflare completes the TLS handshake (pinning OK),
            // then rejects the garbage bearer token. 400 (malformed token
            // shape) and 401 (unrecognized token) both prove the handshake
            // reached the server — the point of this test.
            XCTAssertTrue(
                [400, 401].contains(http.statusCode),
                "Expected 400/401; got \(http.statusCode) — if 0/-1 the handshake path misbehaved."
            )
        }.resume()

        wait(for: [exp], timeout: 10)
    }

    // MARK: - Verdict (the pure decision, testable without a live handshake)

    private func makeDelegate(enabled: Bool) -> CertificatePinningDelegate {
        CertificatePinningDelegate(
            pinnedHosts: .init(hostToSPKIHashes: ["api.cloudflare.com": ["PIN_A", "PIN_B"]]),
            enabled: enabled
        )
    }

    func test_verdict_chainContainsPinnedHash_isPinnedMatch() {
        let delegate = makeDelegate(enabled: true)
        // A real chain hash plus one of our pins.
        let verdict = delegate.verdict(host: "api.cloudflare.com", chainSPKIHashes: ["leaf_xyz", "PIN_B"])
        XCTAssertEqual(verdict, .pinnedMatch)
    }

    func test_verdict_chainMissingPinnedHash_isPinnedMismatch() {
        let delegate = makeDelegate(enabled: true)
        // Trusted chain, but none of its SPKIs are pinned → must reject.
        let verdict = delegate.verdict(host: "api.cloudflare.com", chainSPKIHashes: ["leaf_xyz", "intermediate_qrs"])
        XCTAssertEqual(verdict, .pinnedMismatch)
    }

    func test_verdict_emptyChain_isPinnedMismatch() {
        // Fail closed: an empty chain never matches a pin.
        let delegate = makeDelegate(enabled: true)
        XCTAssertEqual(delegate.verdict(host: "api.cloudflare.com", chainSPKIHashes: []), .pinnedMismatch)
    }

    func test_verdict_disabled_isNotApplicable_evenWithMatchingHash() {
        // With pinning off, even a chain that WOULD match must defer, never
        // reject — this is the kill-switch escape hatch.
        let delegate = makeDelegate(enabled: false)
        XCTAssertEqual(delegate.verdict(host: "api.cloudflare.com", chainSPKIHashes: ["PIN_A"]), .notApplicable)
    }

    func test_verdict_unknownHost_isNotApplicable() {
        let delegate = makeDelegate(enabled: true)
        XCTAssertEqual(delegate.verdict(host: "example.org", chainSPKIHashes: ["PIN_A"]), .notApplicable)
    }

    func test_nonServerTrustChallenge_performsDefaultHandling() {
        let delegate = CertificatePinningDelegate(enabled: true)
        let exp = expectation(description: "challenge")
        let space = URLProtectionSpace(
            host: "api.cloudflare.com",
            port: 443,
            protocol: NSURLProtectionSpaceHTTPS,
            realm: nil,
            authenticationMethod: NSURLAuthenticationMethodHTTPBasic
        )
        let challenge = URLAuthenticationChallenge(
            protectionSpace: space,
            proposedCredential: nil,
            previousFailureCount: 0,
            failureResponse: nil,
            error: nil,
            sender: DummySender()
        )
        delegate.urlSession(URLSession.shared, didReceive: challenge) { disposition, _ in
            XCTAssertEqual(disposition, .performDefaultHandling)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1)
    }

    // MARK: - Rejection reporting (audit 2026-12, B-01)

    func test_disposition_mismatchRejectsAndIsCounted() {
        let delegate = makeDelegate(enabled: true)
        XCTAssertEqual(delegate.trustRejectionCount, 0)
        XCTAssertEqual(delegate.disposition(for: .pinnedMismatch), .cancelAuthenticationChallenge)
        XCTAssertEqual(delegate.trustRejectionCount, 1)
        XCTAssertEqual(delegate.disposition(for: .pinnedMatch), .useCredential)
        XCTAssertEqual(delegate.disposition(for: .notApplicable), .performDefaultHandling)
        XCTAssertEqual(delegate.trustRejectionCount, 1, "Only rejections are counted")
    }

    private func makePinnedMockClient(delegate: CertificatePinningDelegate) -> APIClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        let limiter = RateLimiter(config: .init(maxRetries: 0, baseDelay: 0.01, maxDelay: 0.01, jitterRange: 0...0))
        return APIClient(config: .init(session: session, rateLimiter: limiter, tokenProvider: { "t" }))
    }

    func test_pinRejection_surfacesAsCertificatePinningFailed() async {
        defer { MockURLProtocol.reset() }
        let delegate = makeDelegate(enabled: true)
        MockURLProtocol.handler = { _ in
            // What URLSession does after `cancelAuthenticationChallenge`.
            _ = delegate.disposition(for: .pinnedMismatch)
            throw URLError(.cancelled)
        }
        let client = makePinnedMockClient(delegate: delegate)
        do {
            let _: APIResponse<TokenVerification> = try await client.get(Endpoints.verifyToken, queryItems: [])
            XCTFail("Expected error")
        } catch let error as CloudflareAPIError {
            XCTAssertEqual(error, .certificatePinningFailed)
            XCTAssertEqual(error.recoveryAction.isUpdateApp, true)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func test_cancelledWithoutRejection_staysCancelled() async {
        defer { MockURLProtocol.reset() }
        let delegate = makeDelegate(enabled: true)
        MockURLProtocol.handler = { _ in throw URLError(.cancelled) }
        let client = makePinnedMockClient(delegate: delegate)
        do {
            let _: APIResponse<TokenVerification> = try await client.get(Endpoints.verifyToken, queryItems: [])
            XCTFail("Expected error")
        } catch let error as CloudflareAPIError {
            XCTAssertEqual(error, .cancelled)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    // MARK: - Redirects (audit 2026-12, I-04)

    func test_redirect_sameHost_isFollowed() {
        let original = URL(string: "https://api.cloudflare.com/client/v4/zones")!
        let next = URLRequest(url: URL(string: "https://api.cloudflare.com/client/v4/zones?page=2")!)
        XCTAssertEqual(CertificatePinningDelegate.allowedRedirect(from: original, to: next), next)
    }

    func test_redirect_otherHost_isRefused() {
        let original = URL(string: "https://api.cloudflare.com/client/v4/zones")!
        let next = URLRequest(url: URL(string: "https://evil.example.com/client/v4/zones")!)
        XCTAssertNil(CertificatePinningDelegate.allowedRedirect(from: original, to: next))
    }

    func test_redirect_downgradeToHTTP_isRefused() {
        let original = URL(string: "https://api.cloudflare.com/client/v4/zones")!
        let next = URLRequest(url: URL(string: "http://api.cloudflare.com/client/v4/zones")!)
        XCTAssertNil(CertificatePinningDelegate.allowedRedirect(from: original, to: next))
    }

    // MARK: - Helpers

    private func makeChallenge(host: String) -> URLAuthenticationChallenge {
        let space = URLProtectionSpace(
            host: host,
            port: 443,
            protocol: NSURLProtectionSpaceHTTPS,
            realm: nil,
            authenticationMethod: NSURLAuthenticationMethodServerTrust
        )
        return URLAuthenticationChallenge(
            protectionSpace: space,
            proposedCredential: nil,
            previousFailureCount: 0,
            failureResponse: nil,
            error: nil,
            sender: DummySender()
        )
    }
}

private final class DummySender: NSObject, URLAuthenticationChallengeSender {
    func use(_ credential: URLCredential, for challenge: URLAuthenticationChallenge) {}
    func continueWithoutCredential(for challenge: URLAuthenticationChallenge) {}
    func cancel(_ challenge: URLAuthenticationChallenge) {}
}

private extension RecoveryAction {
    var isUpdateApp: Bool {
        if case .updateApp = self { return true }
        return false
    }
}
