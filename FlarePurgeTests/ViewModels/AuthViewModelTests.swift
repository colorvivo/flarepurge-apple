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
}

final class InMemoryAccountStore: AccountStoring, @unchecked Sendable {
    private var accounts: [StoredAccount] = []
    private var activeID: String?

    func loadAccounts() throws -> [StoredAccount] { accounts }
    func saveAccounts(_ accounts: [StoredAccount]) throws { self.accounts = accounts }
    func activeAccountID() -> String? { activeID }
    func setActiveAccountID(_ id: String?) { activeID = id }
}
