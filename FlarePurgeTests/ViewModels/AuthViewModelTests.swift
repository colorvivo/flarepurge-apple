import XCTest
@testable import FlarePurge
import CloudflareKit

@MainActor
final class AuthViewModelTests: XCTestCase {
    func test_advanceFromWelcomeMovesToExplain() {
        let appState = AppState(
            keychain: EphemeralKeychain(),
            accountStore: InMemoryAccountStore()
        )
        let vm = AuthViewModel(appState: appState)
        XCTAssertEqual(vm.step, .welcome)
        vm.advanceFromWelcome()
        XCTAssertEqual(vm.step, .explainToken)
    }

    func test_resetClearsTokenAndStep() {
        let appState = AppState(
            keychain: EphemeralKeychain(),
            accountStore: InMemoryAccountStore()
        )
        let vm = AuthViewModel(appState: appState)
        vm.tokenInput = "abc"
        vm.advanceFromWelcome()
        vm.advanceFromExplain()
        vm.reset()
        XCTAssertEqual(vm.step, .welcome)
        XCTAssertEqual(vm.tokenInput, "")
    }

    /// QA 1.8: a token typed with an Arabic keyboard was sent and came back
    /// as "Invalid request headers (HTTP 400)". It is now rejected locally:
    /// the step stays on the paste screen with a clear message.
    func test_submitToken_rejectsNonASCIITokenWithoutSendingIt() async {
        let appState = AppState(keychain: EphemeralKeychain(), accountStore: InMemoryAccountStore())
        let vm = AuthViewModel(appState: appState)
        vm.step = .pasteToken
        vm.tokenInput = "  شسيبلاتنمكطشسيب  "
        await vm.submitToken()
        XCTAssertEqual(vm.step, .pasteToken)
        XCTAssertEqual(vm.tokenProblem, String(localized: APITokenFormat.Problem.invalidCharacters.userMessage))

        vm.tokenInput = "abc def"
        await vm.submitToken()
        XCTAssertEqual(vm.step, .pasteToken)
        XCTAssertNotNil(vm.tokenProblem)

        vm.tokenInput = "   "
        await vm.submitToken()
        XCTAssertEqual(vm.step, .pasteToken)
        XCTAssertNil(vm.tokenProblem, "Blank input is ignored, not reported")
    }

    /// QA 1.8: both wizard steps list the same two permissions; the link
    /// must pre-select exactly those (verify and /accounts need none).
    func test_tokenTemplatePreselectsOnlyZoneReadAndCachePurge() throws {
        let components = try XCTUnwrap(URLComponents(url: Constants.ExternalLinks.cloudflareTokenTemplate,
                                                     resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.host, "dash.cloudflare.com")
        XCTAssertEqual(components.path, "/profile/api-tokens")
        let keys = try XCTUnwrap(components.queryItems?.first { $0.name == "permissionGroupKeys" }?.value)
        let groups = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(keys.utf8)) as? [[String: String]])
        XCTAssertEqual(groups.map { "\($0["key"]!)/\($0["type"]!)" }, ["zone/read", "cache/purge"])
        XCTAssertEqual(components.queryItems?.first { $0.name == "zoneId" }?.value, "all")
        XCTAssertEqual(components.queryItems?.first { $0.name == "accountId" }?.value, "*")
    }
}

final class InMemoryAccountStore: AccountStoring, @unchecked Sendable {
    private var accounts: [StoredAccount] = []
    private var activeID: String?

    func loadAccounts() throws -> [StoredAccount] { accounts }
    func saveAccounts(_ accounts: [StoredAccount]) throws { self.accounts = accounts }
    func activeAccountID() -> String? { activeID }
    func setActiveAccountID(_ id: String?) { activeID = id }
}
