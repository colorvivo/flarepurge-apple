import Foundation
import Observation
import CloudflareKit

@Observable
@MainActor
final class AuthViewModel {
    enum Step: Equatable {
        case welcome
        case explainToken
        case pasteToken
        case validating
        case labelPrompt(accounts: [Account])
        case missingScope(String?)
        case success(accounts: [Account])
        case failure(CloudflareAPIError)
        /// The token is already saved under this account label.
        case duplicate(label: String)
    }

    var step: Step = .welcome
    var tokenInput: String = ""
    var labelInput: String = ""
    /// Why the pasted text cannot be a token (checked locally, never sent).
    /// Shown under the token field; the step stays `.pasteToken`.
    var tokenProblem: String?

    private var pendingToken: String?
    private var pendingAccounts: [Account] = []

    private let appState: AppState
    /// When set, a valid token replaces this account's token (its label,
    /// favorites and history stay) instead of adding a new account.
    let replacing: StoredAccount?

    init(appState: AppState, replacing: StoredAccount? = nil) {
        self.appState = appState
        self.replacing = replacing
    }

    func advanceFromWelcome() {
        step = .explainToken
    }

    func advanceFromExplain() {
        step = .pasteToken
    }

    func reset() {
        step = .welcome
        tokenInput = ""
        labelInput = ""
        tokenProblem = nil
        pendingToken = nil
        pendingAccounts = []
    }

    func submitToken() async {
        tokenProblem = nil
        // Checked here, before anything is sent: a token with spaces inside
        // or non-Latin characters used to reach Cloudflare and come back as
        // "Invalid request headers (HTTP 400)".
        let trimmed: String
        switch APITokenFormat.normalize(tokenInput) {
        case .success(let token):
            trimmed = token
        case .failure(.empty):
            return
        case .failure(let problem):
            ErrorDisplay.log(problem, operation: "auth.tokenFormat")
            let message = String(localized: problem.userMessage)
            tokenProblem = message
            Announcer.announce(message)
            return
        }
        // Same token pasted twice: say which account has it instead of
        // creating a second, identical account.
        if let existing = appState.account(withToken: trimmed) {
            step = .duplicate(label: existing.label)
            return
        }
        step = .validating
        do {
            let result = try await validate(token: trimmed)
            if let replacing {
                try await appState.replaceToken(of: replacing, with: trimmed,
                                                cloudflareAccountID: result.accounts.first?.id)
                step = .success(accounts: result.accounts)
                return
            }
            pendingToken = trimmed
            pendingAccounts = result.accounts
            labelInput = suggestedLabel(for: result.accounts)
            step = .labelPrompt(accounts: result.accounts)
        } catch let error as CloudflareAPIError {
            ErrorDisplay.log(error, operation: "auth.submitToken")
            if case .forbidden(let scope) = error {
                step = .missingScope(scope)
            } else {
                step = .failure(error)
            }
        } catch {
            ErrorDisplay.log(error, operation: "auth.submitToken")
            step = .failure(.unknown(""))
        }
    }

    func confirmLabel() {
        guard let token = pendingToken else { return }
        do {
            try persist(token: token, accounts: pendingAccounts, label: labelInput)
            step = .success(accounts: pendingAccounts)
            pendingToken = nil
            pendingAccounts = []
        } catch {
            ErrorDisplay.log(error, operation: "auth.confirmLabel")
            step = .failure(.unknown(""))
        }
    }

    func completeOnboarding() {
        guard case .success = step else { return }
        appState.loadExistingSession()
        step = .welcome
        tokenInput = ""
        labelInput = ""
    }

    private func validate(token: String) async throws -> TokenValidationResult {
        // Use the shared session config so cert pinning, headers and timeouts are
        // identical to the main client — no auditable bypass during onboarding.
        // A delegate-backed URLSession strongly retains its pinning delegate (and
        // itself) until invalidated, so finish it once validation returns to avoid
        // leaking one session + delegate per onboarding attempt. The `await` above
        // has already completed by the time this `defer` runs, so finishing tasks
        // (rather than cancelling) is safe.
        let session = APIClient.makeSession()
        defer { session.finishTasksAndInvalidate() }
        let client = APIClient(config: .init(
            session: session,
            tokenProvider: { token }
        ))
        let service = AuthService(client: client)
        return try await service.validateAndFetchAccounts()
    }

    private func persist(token: String, accounts: [Account], label: String) throws {
        let primaryAccount = accounts.first
        let localID = UUID().uuidString
        let cloudflareAccountID = primaryAccount?.id
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalLabel = trimmedLabel.isEmpty ? suggestedLabel(for: accounts) : trimmedLabel
        let keychainAccountKey = "cfToken-\(localID)"
        try appState.keychain.save(token: token, forAccount: keychainAccountKey)

        let stored = StoredAccount(
            id: localID,
            cloudflareAccountID: cloudflareAccountID,
            label: finalLabel,
            tokenKeychainAccount: keychainAccountKey
        )
        try appState.addAccount(stored)
    }

    static func duplicateMessage(label: String) -> String {
        String(localized: "tokenWizard.duplicate",
               defaultValue: "This token is already saved as “\(label)”.")
    }

    private func suggestedLabel(for accounts: [Account]) -> String {
        if let name = accounts.first?.name, !name.isEmpty {
            // Strip redundant "'s Account" that Cloudflare appends to personal accounts.
            if let range = name.range(of: "'s Account") {
                return String(name[..<range.lowerBound])
            }
            return name
        }
        let index = appState.accounts.count + 1
        return String(localized: "accounts.defaultLabel", defaultValue: "API key \(index)")
    }
}
