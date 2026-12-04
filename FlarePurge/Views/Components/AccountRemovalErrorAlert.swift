import SwiftUI
import CloudflareKit

/// Alert shown when an account could not be removed because its token could
/// not be deleted from the Keychain (security audit 2026-12, B-05). The
/// account is kept so the user can retry; we never report a token as removed
/// while it is still on the device.
struct AccountRemovalErrorAlert: ViewModifier {
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        content.alert(
            Text(String(localized: "accounts.remove.error.title",
                        defaultValue: "Couldn't remove the account")),
            isPresented: $isPresented
        ) {
            Button(role: .cancel) {
                isPresented = false
            } label: {
                Text("action.done", bundle: .main)
            }
        } message: {
            Text(String(localized: "accounts.remove.error.message",
                        defaultValue: "The token could not be deleted from the Keychain, so the account was kept. Try again; if it keeps failing, restart the device."))
        }
    }
}

extension View {
    func accountRemovalErrorAlert(isPresented: Binding<Bool>) -> some View {
        modifier(AccountRemovalErrorAlert(isPresented: isPresented))
    }
}

extension AppState {
    /// Removes the account; returns `false` (and logs) if the keychain delete failed.
    @discardableResult
    func removeAccountReportingFailure(_ account: StoredAccount) -> Bool {
        do {
            try removeAccount(account)
            return true
        } catch {
            ErrorDisplay.log(error, operation: "accounts.remove")
            return false
        }
    }
}

/// Asks before removing an account (UX audit 2026-12, U-3). Removing deletes
/// the token from this device, and getting it back means creating a new one
/// in Cloudflare, so a swipe or a menu item alone must not do it. Cancel is
/// the default button.
struct AccountRemovalConfirmation: ViewModifier {
    @Binding var pending: StoredAccount?
    let onConfirm: (StoredAccount) -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(
            Text(String(
                format: String(localized: "accounts.remove.confirm.title",
                               defaultValue: "Remove “%@”?"),
                pending?.label ?? ""
            )),
            isPresented: Binding(
                get: { pending != nil },
                set: { if !$0 { pending = nil } }
            ),
            titleVisibility: .visible,
            presenting: pending
        ) { account in
            Button(role: .destructive) {
                pending = nil
                onConfirm(account)
            } label: {
                Text("accounts.remove.confirm.cta", bundle: .main)
            }
            Button(role: .cancel) {
                pending = nil
            } label: {
                Text("action.cancel", bundle: .main)
            }
            .keyboardShortcut(.defaultAction)
        } message: { _ in
            Text("accounts.remove.confirm.message", bundle: .main)
        }
        #if os(macOS)
        .dialogSeverity(.critical)
        #endif
    }
}

extension View {
    func accountRemovalConfirmation(
        pending: Binding<StoredAccount?>,
        onConfirm: @escaping (StoredAccount) -> Void
    ) -> some View {
        modifier(AccountRemovalConfirmation(pending: pending, onConfirm: onConfirm))
    }
}
