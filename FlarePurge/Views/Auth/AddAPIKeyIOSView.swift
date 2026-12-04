#if os(iOS)
import SwiftUI
import EditionKit
import UIKit
import CloudflareKit

/// iOS single-step Add API key form — port of `ios-04-add-api-key.png`.
/// Replaces the multi-step `TokenWizardView` flow on iPhone. On Mac/iPad
/// the wizard-based `AddAccountSheet` is still used.
///
/// Flow: user enters label + token, taps Save. We call `submitToken()` to
/// verify with Cloudflare + populate accounts, then `confirmLabel()` to
/// persist to Keychain. If verification fails we surface the error inline
/// without closing the sheet.
struct AddAPIKeyIOSView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let onCompleted: () -> Void

    @State private var viewModel: AuthViewModel
    @State private var reveal = false
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    /// `replacing`: enter a new token for this account (its token was
    /// rejected) instead of adding an account. The label field is hidden.
    init(appState: AppState, replacing: StoredAccount? = nil, onCompleted: @escaping () -> Void) {
        let vm = AuthViewModel(appState: appState, replacing: replacing)
        vm.step = .pasteToken
        self._viewModel = State(initialValue: vm)
        self.onCompleted = onCompleted
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Eyebrow + title
                    VStack(alignment: .leading, spacing: 10) {
                        IOSOverline(text: String(localized: "ios.addKey.eyebrow.credentials", defaultValue: "Credentials"))
                        Text(String(localized: "ios.addKey.title",
                                    defaultValue: "Paste your token."))
                            .fpFont(size: 28, weight: .heavy)
                            .tracking(-0.6)
                            .foregroundStyle(.primary)
                        Text(String(localized: "ios.addKey.body",
                                    defaultValue: "We verify it with Cloudflare, store it in the Keychain, and never send it anywhere else."))
                            .fpFont(size: 14)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)

                    // Label field (not when replacing a token: the account keeps its label)
                    if viewModel.replacing == nil {
                        fieldCard(
                            label: String(localized: "tokenWizard.labelField.label", defaultValue: "label").capitalized(with: .current),
                            hint: nil
                        ) {
                            TextField(
                                String(localized: "accounts.labelPlaceholder", defaultValue: "Label"),
                                text: Binding(
                                    get: { viewModel.labelInput },
                                    set: { viewModel.labelInput = $0 }
                                )
                            )
                            .textFieldStyle(.plain)
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                            .fpFont(size: 16)
                            .foregroundStyle(.primary)
                        }
                        .padding(.horizontal, 16)
                    }

                    // API token field
                    fieldCard(
                        label: String(localized: "ios.addKey.field.apiToken", defaultValue: "API token"),
                        hint: String(localized: "ios.addKey.field.apiToken.hint", defaultValue: "paste / type")
                    ) {
                        HStack(spacing: 10) {
                            Group {
                                if reveal {
                                    TextField(
                                        "wT••••••••••••••••••",
                                        text: Binding(
                                            get: { viewModel.tokenInput },
                                            set: { viewModel.tokenInput = $0 }
                                        )
                                    )
                                } else {
                                    SecureField(
                                        "wT••••••••••••••••••",
                                        text: Binding(
                                            get: { viewModel.tokenInput },
                                            set: { viewModel.tokenInput = $0 }
                                        )
                                    )
                                }
                            }
                            .textFieldStyle(.plain)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .fpFont(size: 15, design: .monospaced)
                            .foregroundStyle(.primary)

                            Button {
                                reveal.toggle()
                            } label: {
                                Image(systemName: reveal ? "eye.slash" : "eye")
                                    .fpFont(size: 15)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(String(
                                localized: "a11y.toggleReveal",
                                defaultValue: "Toggle token visibility"
                            )))
                        }
                    }
                    .padding(.horizontal, 16)

                    // Paste from clipboard
                    Button {
                        if let pasted = UIPasteboard.general.string {
                            viewModel.tokenInput = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
                            Haptic.lightSelection.play()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "doc.on.clipboard")
                                .fpFont(size: 14, weight: .semibold)
                            Text(String(localized: "tokenWizard.paste.cta",
                                        defaultValue: "Paste from clipboard"))
                                .fpFont(size: 15, weight: .semibold)
                        }
                        .foregroundStyle(FPColor.iOS.accentText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(FPColor.iOS.accentSoft, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .strokeBorder(FPColor.iOS.accent.opacity(0.4), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)

                    // Required permissions
                    VStack(alignment: .leading, spacing: 10) {
                        IOSOverline(text: String(localized: "ios.addKey.eyebrow.requiredPermissions", defaultValue: "Required permissions"))
                            .padding(.horizontal, 20)

                        VStack(spacing: 0) {
                            permissionRowIOS(
                                name: "Zone · Read",
                                desc: String(localized: "mac.perm.zoneRead.desc",
                                             defaultValue: "Read zones to list them")
                            )
                            Rectangle()
                                .fill(FPColor.iOS.borderSoft)
                                .frame(height: 0.5)
                                .padding(.leading, 48)
                            permissionRowIOS(
                                name: "Zone · Cache Purge",
                                desc: String(localized: "mac.perm.cachePurge.desc",
                                             defaultValue: "Purge cache per zone")
                            )
                            // Extra permissions of the linked edition (empty in the free one).
                            ForEach(appState.edition.extraTokenPermissions()) { permission in
                                Rectangle()
                                    .fill(FPColor.iOS.borderSoft)
                                    .frame(height: 0.5)
                                    .padding(.leading, 48)
                                permissionRowIOS(name: permission.name, desc: permission.purpose)
                            }
                        }
                        .background(FPColor.iOS.card, in: RoundedRectangle(cornerRadius: 18))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18)
                                .strokeBorder(FPColor.iOS.border, lineWidth: 1)
                        )
                        .padding(.horizontal, 16)
                    }

                    if let errorMessage {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(FPColor.iOS.red)
                            Text(errorMessage)
                                .fpFont(size: 13)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(FPColor.iOS.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(FPColor.iOS.red.opacity(0.3), lineWidth: 1)
                        )
                        .padding(.horizontal, 16)
                    }

                    Color.clear.frame(height: 32)
                }
                .padding(.top, 8)
            }
            .navigationTitle(Text(navigationTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text("action.cancel", bundle: .main)
                    }
                    .disabled(isSubmitting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSubmitting {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(String(localized: "action.save", defaultValue: "Save"))
                                .fontWeight(.bold)
                        }
                    }
                    .disabled(!canSave || isSubmitting)
                }
            }
        }
    }

    private var navigationTitle: String {
        if let replacing = viewModel.replacing {
            return String(localized: "accounts.replaceToken.title",
                          defaultValue: "New token for “\(replacing.label)”")
        }
        return String(localized: "accounts.add", defaultValue: "Add API key")
    }

    @ViewBuilder
    private func fieldCard<Input: View>(
        label: String,
        hint: String?,
        @ViewBuilder content: () -> Input
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                IOSOverline(text: label)
                Spacer()
                if let hint {
                    Text(hint)
                        .fpFont(size: 11, design: .monospaced)
                        .foregroundStyle(.secondary)
                }
            }
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(FPColor.iOS.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(FPColor.iOS.border, lineWidth: 1)
        )
    }

    @ViewBuilder
    private func permissionRowIOS(name: String, desc: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(FPColor.iOS.green.opacity(0.15))
                    .frame(width: 22, height: 22)
                Image(systemName: "checkmark")
                    .fpFont(size: 11, weight: .bold)
                    .foregroundStyle(FPColor.iOS.green)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                    .fpFont(size: 14, weight: .medium, design: .monospaced)
                    .foregroundStyle(.primary)
                Text(desc)
                    .fpFont(size: 12)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var canSave: Bool {
        !viewModel.tokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func save() async {
        errorMessage = nil
        isSubmitting = true
        defer { isSubmitting = false }
        await viewModel.submitToken()
        if let problem = viewModel.tokenProblem {
            // Not a token at all (checked locally; nothing was sent).
            errorMessage = problem
            Haptic.error.play()
            return
        }
        switch viewModel.step {
        case .labelPrompt:
            // If user didn't type a label, the VM has a default suggestion.
            if viewModel.labelInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                viewModel.labelInput = "Cloudflare"
            }
            viewModel.confirmLabel()
            Haptic.success.play()
            onCompleted()
            dismiss()
        case .missingScope(let scope):
            errorMessage = CloudflareAPIError.forbidden(missingScope: scope).localizedDescription
            Haptic.error.play()
        case .failure(let error):
            errorMessage = error.localizedDescription
            Haptic.error.play()
        case .duplicate(let label):
            errorMessage = AuthViewModel.duplicateMessage(label: label)
            viewModel.step = .pasteToken
            Haptic.warning.play()
        case .success:
            // Multi-account edge case — pass through.
            Haptic.success.play()
            onCompleted()
            dismiss()
        default:
            errorMessage = String(localized: "tokenWizard.failure.generic",
                                  defaultValue: "Verification failed. Check the token and try again.")
            Haptic.error.play()
        }
    }
}
#endif
