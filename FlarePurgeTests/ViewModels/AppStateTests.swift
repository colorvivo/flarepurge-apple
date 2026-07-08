import XCTest
@testable import FlarePurge
import CloudflareKit

@MainActor
final class AppStateTests: XCTestCase {
    private func makeState() -> AppState {
        AppState(
            keychain: EphemeralKeychain(),
            accountStore: InMemoryAccountStore()
        )
    }

    private func makeAccount(id: String = UUID().uuidString, label: String = "Primary") -> StoredAccount {
        StoredAccount(
            id: id,
            cloudflareAccountID: "cf_\(id.prefix(4))",
            label: label,
            tokenKeychainAccount: "cfToken-\(id)"
        )
    }

    func test_addAccount_setsActive() throws {
        let state = makeState()
        let account = makeAccount()
        try state.addAccount(account)
        XCTAssertEqual(state.activeAccount?.id, account.id)
        XCTAssertEqual(state.accounts.count, 1)
    }

    func test_switchToAccount_changesActive() throws {
        let state = makeState()
        let a = makeAccount(label: "A")
        let b = makeAccount(label: "B")
        try state.addAccount(a)
        try state.addAccount(b)
        state.switchToAccount(a)
        XCTAssertEqual(state.activeAccount?.id, a.id)
        state.switchToAccount(b)
        XCTAssertEqual(state.activeAccount?.id, b.id)
    }

    func test_switchToAccount_ignoresUnknown() throws {
        let state = makeState()
        let a = makeAccount(label: "A")
        try state.addAccount(a)
        let ghost = makeAccount(label: "ghost")
        state.switchToAccount(ghost)
        XCTAssertEqual(state.activeAccount?.id, a.id, "Unknown accounts must not become active")
    }

    func test_removeActiveAccount_promotesAnother() throws {
        let state = makeState()
        let a = makeAccount(label: "A")
        let b = makeAccount(label: "B")
        try state.addAccount(a)
        try state.addAccount(b)
        state.switchToAccount(a)
        state.removeAccount(a)
        XCTAssertEqual(state.accounts.count, 1)
        XCTAssertEqual(state.activeAccount?.id, b.id, "Removing the active account should promote the remaining one")
    }

    func test_removeLastAccount_clearsActiveAndLogsOut() throws {
        let state = makeState()
        let a = makeAccount()
        try state.addAccount(a)
        state.removeAccount(a)
        XCTAssertNil(state.activeAccount)
        XCTAssertEqual(state.authStatus, .unauthenticated)
        XCTAssertTrue(state.accounts.isEmpty)
    }

    func test_renameAccount_updatesLabelAndActive() throws {
        let state = makeState()
        let a = makeAccount(label: "Old")
        try state.addAccount(a)
        state.renameAccount(a, to: "New")
        XCTAssertEqual(state.activeAccount?.label, "New")
        XCTAssertEqual(state.accounts.first?.label, "New")
    }

    func test_renameAccount_ignoresEmptyLabel() throws {
        let state = makeState()
        let a = makeAccount(label: "Keep")
        try state.addAccount(a)
        state.renameAccount(a, to: "   ")
        XCTAssertEqual(state.activeAccount?.label, "Keep", "Whitespace-only labels must be rejected")
    }

    func test_signOutAll_clearsEverything() throws {
        let state = makeState()
        try state.addAccount(makeAccount(label: "A"))
        try state.addAccount(makeAccount(label: "B"))
        state.signOutAll()
        XCTAssertTrue(state.accounts.isEmpty)
        XCTAssertNil(state.activeAccount)
        XCTAssertEqual(state.authStatus, .unauthenticated)
    }
}
