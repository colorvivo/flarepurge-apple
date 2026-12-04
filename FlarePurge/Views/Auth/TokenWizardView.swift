import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
import CloudflareKit
import EditionKit

struct TokenWizardView: View {
    @Environment(AppState.self) private var appState
    @State private var viewModel: AuthViewModel
    let onCompleted: (() -> Void)?

    init(appState: AppState, startAt: AuthViewModel.Step = .welcome, replacing: StoredAccount? = nil,
         onCompleted: (() -> Void)? = nil) {
        let vm = AuthViewModel(appState: appState, replacing: replacing)
        vm.step = startAt
        _viewModel = State(initialValue: vm)
        self.onCompleted = onCompleted
    }

    var body: some View {
        Group {
            switch viewModel.step {
            case .welcome:
                WelcomeStep(onContinue: viewModel.advanceFromWelcome)
            case .explainToken:
                ExplainTokenStep(onContinue: viewModel.advanceFromExplain)
            case .pasteToken:
                PasteTokenStep(
                    tokenInput: Binding(
                        get: { viewModel.tokenInput },
                        set: { viewModel.tokenInput = $0 }
                    ),
                    problem: viewModel.tokenProblem,
                    onSubmit: { Task { await viewModel.submitToken() } }
                )
            case .validating:
                ValidatingStep()
            case .labelPrompt(let accounts):
                LabelPromptStep(
                    label: Binding(
                        get: { viewModel.labelInput },
                        set: { viewModel.labelInput = $0 }
                    ),
                    accountHint: accounts.first.map { $0.name },
                    onConfirm: viewModel.confirmLabel
                )
            case .missingScope(let scope):
                MissingScopeStep(scope: scope, onRetry: viewModel.reset)
            case .success(let accounts):
                SuccessStep(
                    accountCount: accounts.count,
                    onContinue: {
                        viewModel.completeOnboarding()
                        onCompleted?()
                    }
                )
            case .failure(let error):
                FailureStep(message: error.localizedDescription, onRetry: viewModel.reset)
            case .duplicate(let label):
                FailureStep(message: AuthViewModel.duplicateMessage(label: label), onRetry: viewModel.reset)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .fpAnimation(.easeInOut(duration: 0.2), value: viewModel.step)
        .environment(\.extraTokenPermissions, appState.edition.extraTokenPermissions())
    }
}

private struct WelcomeStep: View {
    let onContinue: () -> Void

    var body: some View {
        // At the largest accessibility text sizes the screen is taller than
        // the display: scroll instead of pushing "Get started" off screen.
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)

            // Hero — uses the real app icon + orange shadow glow per mock6
            Image("AppIconPreview")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 96, height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
                .shadow(color: FPColor.accent.opacity(0.3), radius: 15, x: 0, y: 10)
                .padding(.bottom, 22)
                .accessibilityHidden(true)

            // Bicolor wordmark
            HStack(spacing: 0) {
                Text("Flare")
                    // Wordmark (logotype): keeps the brand orange.
                    .foregroundStyle(FPColor.accent)
                Text("Purge")
                    .foregroundStyle(FPColor.text)
            }
            .fpFont(size: 30, weight: .semibold)
            .tracking(-0.75)
            // A logotype: "Flare" stays on the left in right-to-left languages.
            .environment(\.layoutDirection, .leftToRight)

            // Mono strap line — matches mock6 subtitle pattern
            Text(String(localized: "mac.welcome.strap",
                        defaultValue: "Cloudflare cache, three taps."))
                .fpFont(size: 12, design: .monospaced)
                .tracking(0.48)
                .foregroundStyle(FPColor.textMuted)
                .padding(.top, 6)

            // Primary marketing line + body
            VStack(spacing: 10) {
                Text("onboarding.step1.title", bundle: .main)
                    .fpFont(size: 18, weight: .semibold)
                    .tracking(-0.2)
                    .foregroundStyle(FPColor.text)
                    .multilineTextAlignment(.center)
                Text("onboarding.step1.subtitle", bundle: .main)
                    .fpFont(size: 13)
                    .foregroundStyle(FPColor.textDim)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 380)
            }
            .padding(.top, 22)

            Spacer(minLength: 20)

            // Trust badges — grid of 3 panel tiles
            HStack(spacing: 10) {
                TrustBadge(icon: "lock.shield.fill", text: "mac.onboarding.trust.keychain")
                TrustBadge(icon: "network.slash", text: "mac.onboarding.trust.noBackend")
                TrustBadge(icon: "eye.slash.fill", text: "mac.onboarding.trust.noTracking")
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 22)

            // Primary CTA — orange-fill style matching mock1's BtnPrimary
            Button(action: onContinue) {
                HStack(spacing: 8) {
                    Text("onboarding.welcome.cta", bundle: .main)
                    Image(systemName: "arrow.right")
                        .fpFont(size: 11, weight: .bold)
                }
                #if os(macOS)
                .fpFont(size: 13, weight: .semibold)
                .foregroundStyle(FPColor.onAccent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(FPColor.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(.white.opacity(0.2), lineWidth: 1)
                        .blendMode(.overlay)
                )
                .shadow(color: FPColor.accent.opacity(0.22), radius: 10, x: 0, y: 4)
                #else
                .frame(maxWidth: .infinity)
                #endif
            }
            #if os(macOS)
            .buttonStyle(.plain)
            #else
            .buttonStyle(.fpBrand)
            .controlSize(.large)
            #endif
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct TrustBadge: View {
    let icon: String
    let text: LocalizedStringResource

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(FPColor.ok.opacity(0.12))
                    .frame(width: 32, height: 32)
                Image(systemName: icon)
                    .fpFont(size: 14)
                    .foregroundStyle(FPColor.ok)
            }
            Text(text)
                .fpFont(size: 10, weight: .medium, design: .monospaced)
                .tracking(0.8)
                .foregroundStyle(FPColor.textMuted)
                .textCase(.uppercase)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .padding(.horizontal, 8)
        .background(FPColor.panel, in: RoundedRectangle(cornerRadius: FPRadius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: FPRadius.md, style: .continuous)
                .strokeBorder(FPColor.border, lineWidth: 1)
        )
    }
}

private struct ExplainTokenStep: View {
    let onContinue: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        #if os(macOS)
        macBody
        #else
        iosBody
        #endif
    }

    #if os(macOS)
    private var macBody: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    MonoTag(text: String(localized: "mac.wizard.createEyebrow",
                                         defaultValue: "Create your Cloudflare token"))
                    Text("tokenWizard.create.title", bundle: .main)
                        .fpFont(size: 22, weight: .semibold)
                        .tracking(-0.44)
                        .foregroundStyle(FPColor.text)
                    Text("tokenWizard.create.body", bundle: .main)
                        .fpFont(size: 13)
                        .lineSpacing(3)
                        .foregroundStyle(FPColor.textDim)
                        .fixedSize(horizontal: false, vertical: true)

                    cloudflareCallout

                    PermissionCard()
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)

            HStack(spacing: 10) {
                Button {
                    openURL(Constants.ExternalLinks.cloudflareTokenTemplate)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.right.square")
                            .fpFont(size: 12, weight: .medium)
                        Text("tokenWizard.create.cta", bundle: .main)
                    }
                    .fpFont(size: 13, weight: .medium)
                    .foregroundStyle(FPColor.textDim)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .overlay(
                        RoundedRectangle(cornerRadius: FPRadius.md, style: .continuous)
                            .strokeBorder(FPColor.border, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)

                Spacer()

                Button(action: onContinue) {
                    HStack(spacing: 6) {
                        Text("mac.explain.haveToken", bundle: .main)
                        Image(systemName: "arrow.right")
                            .fpFont(size: 11, weight: .bold)
                    }
                    .fpFont(size: 13, weight: .semibold)
                    .foregroundStyle(FPColor.onAccent)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(FPColor.accent, in: RoundedRectangle(cornerRadius: FPRadius.md, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: FPRadius.md, style: .continuous)
                            .strokeBorder(.white.opacity(0.2), lineWidth: 1).blendMode(.overlay)
                    )
                    .shadow(color: FPColor.accent.opacity(0.22), radius: 8, x: 0, y: 4)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 8)
            .padding(.top, 10)
        }
    }

    // "Generate token on Cloudflare" callout — port of the callout in mac-mock5.jsx.
    private var cloudflareCallout: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "arrow.up.forward")
                .fpFont(size: 13, weight: .semibold)
                .foregroundStyle(FPColor.accentText)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                Text("mac.explain.callout.title", bundle: .main)
                    .fpFont(size: 12.5, weight: .medium)
                    .foregroundStyle(FPColor.text)
                Text("mac.explain.callout.path", bundle: .main)
                    .fpFont(size: 11.5, design: .monospaced)
                    .foregroundStyle(FPColor.textMuted)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(FPColor.panel, in: RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous)
                .strokeBorder(FPColor.border, lineWidth: 1)
        )
    }
    #endif

    @ViewBuilder
    private var iosBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("tokenWizard.create.title", bundle: .main)
                    .font(.title2.weight(.bold))
                Text("tokenWizard.create.body", bundle: .main)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                PermissionCard()
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 16)
        }
        VStack(spacing: 12) {
            Button {
                openURL(Constants.ExternalLinks.cloudflareTokenTemplate)
            } label: {
                Label {
                    Text("tokenWizard.create.cta", bundle: .main)
                } icon: {
                    Image(systemName: "arrow.up.right.square")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.fpBrand)
            .controlSize(.large)

            Button(action: onContinue) {
                Text("action.continue", bundle: .main)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)
    }
}

private struct PasteTokenStep: View {
    @Binding var tokenInput: String
    /// Why the pasted text cannot be a token, checked before sending it.
    let problem: String?
    let onSubmit: () -> Void

    @ViewBuilder
    private var problemNote: some View {
        if let problem {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(FPColor.err)
                    .accessibilityHidden(true)
                Text(problem)
                    .font(.footnote)
                    .foregroundStyle(FPColor.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("token-format-problem")
        }
    }

    var body: some View {
        #if os(macOS)
        macBody
        #else
        iosBody
        #endif
    }

    #if os(macOS)
    private var macBody: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Header — mock5 pattern
            MonoTag(text: String(localized: "mac.wizard.addDialog",
                                 defaultValue: "Add API key — dialog"))
            Text("tokenWizard.paste.title", bundle: .main)
                .fpFont(size: 22, weight: .semibold)
                .tracking(-0.44)
                .foregroundStyle(FPColor.text)

            // Dashed form preview card (mock5 style)
            VStack(alignment: .leading, spacing: 16) {
                ApiKeyTokenField(
                    label: String(localized: "tokenWizard.tokenField.label", defaultValue: "api token"),
                    hint: String(localized: "tokenWizard.tokenField.hint", defaultValue: "verified against /user/tokens/verify"),
                    placeholder: "wT••••••••••••••••••",
                    token: $tokenInput
                )

                problemNote

                HStack {
                    Spacer()
                    Button(action: onSubmit) {
                        HStack(spacing: 6) {
                            Text("account.verify", bundle: .main)
                            Image(systemName: "arrow.right")
                                .fpFont(size: 11, weight: .bold)
                        }
                        .fpFont(size: 13, weight: .semibold)
                        .foregroundStyle(FPColor.onAccent)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(FPColor.accent, in: RoundedRectangle(cornerRadius: FPRadius.md, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: FPRadius.md, style: .continuous)
                                .strokeBorder(.white.opacity(0.2), lineWidth: 1).blendMode(.overlay)
                        )
                        .shadow(color: FPColor.accent.opacity(0.22), radius: 8, x: 0, y: 4)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.defaultAction)
                    .disabled(tokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(tokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1)
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(FPColor.panel, in: RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous)
                    .strokeBorder(FPColor.accent.opacity(0.33), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            )

            // Permission reminder
            PermissionCard()

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
    }
    #endif

    private var iosBody: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("tokenWizard.paste.title", bundle: .main)
                .font(.title2.weight(.bold))

            RequiredPermissionsHint()

            SecureTokenField(token: $tokenInput)

            problemNote

            #if canImport(UIKit)
            Button {
                if let pasted = UIPasteboard.general.string {
                    tokenInput = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            } label: {
                Label {
                    Text("tokenWizard.paste.cta", bundle: .main)
                } icon: {
                    Image(systemName: "doc.on.clipboard")
                }
            }
            .buttonStyle(.bordered)
            #endif

            Spacer()

            Button(action: onSubmit) {
                Text("action.continue", bundle: .main)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.fpBrand)
            .controlSize(.large)
            .disabled(tokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 8)
    }
}

private struct RequiredPermissionsHint: View {
    @Environment(\.extraTokenPermissions) private var extraPermissions

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lightbulb")
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text("tokenWizard.required.body", bundle: .main)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                FlowLayout(spacing: 6) {
                    ScopeChip(text: "Zone → Zone → Read")
                    ScopeChip(text: "Zone → Cache Purge → Purge")
                    ForEach(extraPermissions) { permission in
                        ScopeChip(text: permission.scopePath)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var totalHeight: CGFloat = 0
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if rowWidth + size.width > maxWidth, rowWidth > 0 {
                totalHeight += rowHeight + spacing
                rowWidth = 0
                rowHeight = 0
            }
            rowWidth += size.width + (rowWidth > 0 ? spacing : 0)
            rowHeight = max(rowHeight, size.height)
        }
        totalHeight += rowHeight
        return CGSize(width: maxWidth.isFinite ? maxWidth : rowWidth, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

private struct ScopeChip: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption.monospaced())
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(.thinMaterial, in: Capsule())
    }
}

private struct SecureTokenField: View {
    @Binding var token: String
    @State private var reveal = false

    var body: some View {
        HStack {
            Group {
                if reveal {
                    TextField("tokenWizard.paste.placeholder", text: $token, axis: .vertical)
                } else {
                    SecureField("tokenWizard.paste.placeholder", text: $token)
                }
            }
            .textFieldStyle(.roundedBorder)
            // No .textContentType(.password): it invites iOS to offer saving
            // the token to iCloud Passwords, contradicting "stays on this
            // device" (security audit 2026-12, B-06).
            #if os(iOS)
            .autocapitalization(.none)
            .disableAutocorrection(true)
            #endif

            Button {
                reveal.toggle()
            } label: {
                Image(systemName: reveal ? "eye.slash" : "eye")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(String(localized: "a11y.toggleReveal", defaultValue: "Toggle token visibility")))
        }
    }
}

private struct LabelPromptStep: View {
    @Binding var label: String
    let accountHint: String?
    let onConfirm: () -> Void

    var body: some View {
        #if os(macOS)
        macBody
        #else
        iosBody
        #endif
    }

    #if os(macOS)
    private var macBody: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Header with success checkmark + mono tag
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(FPColor.ok.opacity(0.15))
                        .frame(width: 22, height: 22)
                    Image(systemName: "checkmark")
                        .fpFont(size: 11, weight: .bold)
                        .foregroundStyle(FPColor.ok)
                }
                MonoTag(text: String(localized: "mac.wizard.tokenVerified",
                                     defaultValue: "Token verified · name it"))
            }

            Text("tokenWizard.labelPrompt.title", bundle: .main)
                .fpFont(size: 22, weight: .semibold)
                .tracking(-0.44)
                .foregroundStyle(FPColor.text)
            Text("tokenWizard.labelPrompt.body", bundle: .main)
                .fpFont(size: 13)
                .foregroundStyle(FPColor.textMuted)
                .fixedSize(horizontal: false, vertical: true)

            // Dashed form preview (mock5)
            VStack(alignment: .leading, spacing: 16) {
                if let accountHint {
                    HStack(spacing: 8) {
                        Image(systemName: "building.2")
                            .fpFont(size: 12)
                            .foregroundStyle(FPColor.accentText)
                        Text(accountHint)
                            .fpFont(size: 12, design: .monospaced)
                            .foregroundStyle(FPColor.text)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(FPColor.accent.opacity(0.10), in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(FPColor.accent.opacity(0.30), lineWidth: 1)
                    )
                }

                ApiKeyTextField(
                    label: String(localized: "tokenWizard.labelField.label", defaultValue: "label"),
                    placeholder: String(localized: "tokenWizard.labelField.placeholder", defaultValue: "e.g. Acme Corp"),
                    value: $label
                )

                HStack {
                    Spacer()
                    Button(action: onConfirm) {
                        HStack(spacing: 6) {
                            Text("action.continue", bundle: .main)
                            Image(systemName: "arrow.right")
                                .fpFont(size: 11, weight: .bold)
                        }
                        .fpFont(size: 13, weight: .semibold)
                        .foregroundStyle(FPColor.onAccent)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(FPColor.accent, in: RoundedRectangle(cornerRadius: FPRadius.md, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: FPRadius.md, style: .continuous)
                                .strokeBorder(.white.opacity(0.2), lineWidth: 1).blendMode(.overlay)
                        )
                        .shadow(color: FPColor.accent.opacity(0.22), radius: 8, x: 0, y: 4)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.defaultAction)
                    .disabled(label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1)
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(FPColor.panel, in: RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous)
                    .strokeBorder(FPColor.accent.opacity(0.33), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            )

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
    }
    #endif

    private var iosBody: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(FPColor.ok.opacity(0.15))
                        .frame(width: 28, height: 28)
                    Image(systemName: "checkmark")
                        .fpFont(size: 12, weight: .bold)
                        .foregroundStyle(FPColor.ok)
                }
                Text("tokenWizard.labelPrompt.title", bundle: .main)
                    .font(.title2.weight(.bold))
            }
            Text("tokenWizard.labelPrompt.body", bundle: .main)
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let accountHint {
                HStack(spacing: 6) {
                    Image(systemName: "building.2")
                        .font(.footnote)
                        .foregroundStyle(FPColor.accentText)
                    Text(accountHint)
                        .fpFont(size: 12, design: .monospaced)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(FPColor.accent.opacity(0.1), in: Capsule())
                .overlay(
                    Capsule().strokeBorder(FPColor.accent.opacity(0.25), lineWidth: 1)
                )
            }
            TextField(
                String(localized: "accounts.labelPlaceholder", defaultValue: "Label"),
                text: $label
            )
            .textFieldStyle(.roundedBorder)
            .font(.body)
            #if os(iOS)
            .textInputAutocapitalization(.words)
            #endif
            Spacer()
            Button(action: onConfirm) {
                Text("action.continue", bundle: .main)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.fpBrand)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 8)
    }
}

private struct ValidatingStep: View {
    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .fill(FPColor.accentGlow)
                    .frame(width: 96, height: 96)
                    .blur(radius: 20)
                ProgressView()
                    .controlSize(.large)
                    .tint(FPColor.accentText)
            }
            Text("tokenWizard.validating", bundle: .main)
                .font(.body)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct MissingScopeStep: View {
    let scope: String?
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 22) {
            ZStack {
                Circle()
                    .fill(FPColor.warn.opacity(0.18))
                    .frame(width: 72, height: 72)
                    .blur(radius: 14)
                Circle()
                    .fill(FPColor.warn.opacity(0.18))
                    .frame(width: 64, height: 64)
                Image(systemName: "exclamationmark.triangle.fill")
                    .fpFont(size: 28, weight: .semibold)
                    .foregroundStyle(FPColor.warn)
            }
            .padding(.top, 8)

            VStack(spacing: 10) {
                Text(CloudflareAPIError.forbidden(missingScope: scope).localizedDescription)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text("tokenWizard.required.body", bundle: .main)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            PermissionCard()
                .padding(.top, 4)

            Spacer()
            Button(action: onRetry) {
                Text("action.retry", bundle: .main)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.fpBrand)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding()
    }
}

private struct FailureStep: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 22) {
            ZStack {
                Circle()
                    .fill(FPColor.err.opacity(0.2))
                    .frame(width: 72, height: 72)
                    .blur(radius: 14)
                Circle()
                    .fill(FPColor.err.opacity(0.18))
                    .frame(width: 64, height: 64)
                Image(systemName: "xmark.octagon.fill")
                    .fpFont(size: 28, weight: .semibold)
                    .foregroundStyle(FPColor.err)
            }
            .padding(.top, 8)

            Text(message)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Spacer()
            Button(action: onRetry) {
                Text("action.retry", bundle: .main)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.fpBrand)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding()
    }
}

private struct SuccessStep: View {
    let accountCount: Int
    let onContinue: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            ZStack {
                Circle()
                    .fill(FPColor.ok.opacity(0.22))
                    .frame(width: 120, height: 120)
                    .blur(radius: 24)
                Circle()
                    .fill(FPColor.ok.opacity(0.15))
                    .frame(width: 96, height: 96)
                Image(systemName: "checkmark.circle.fill")
                    .fpFont(size: 54, weight: .regular)
                    .foregroundStyle(FPColor.ok)
            }
            .padding(.top, 16)

            VStack(spacing: 10) {
                Text("tokenWizard.success.title", bundle: .main)
                    .font(.largeTitle.weight(.bold))
                    .multilineTextAlignment(.center)
                Text("tokenWizard.success.body", bundle: .main)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()
            Button(action: onContinue) {
                Text("action.done", bundle: .main)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.fpBrand)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding()
    }
}
