import SwiftUI
import CloudflareKit
import EditionKit

struct SettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.layoutStyle) private var layoutStyle
    let onAddAccount: (() -> Void)?

    @AppStorage("flarepurge.haptics", store: UserDefaults(suiteName: Constants.Storage.preferencesSuiteName))
    private var hapticsEnabled: Bool = true
    @AppStorage("flarepurge.colorScheme", store: UserDefaults(suiteName: Constants.Storage.preferencesSuiteName))
    private var colorSchemeRaw: String = AppColorSchemeOption.system.rawValue
    @AppStorage("flarepurge.language", store: UserDefaults(suiteName: Constants.Storage.preferencesSuiteName))
    private var languageCode: String = "system"

    init(onAddAccount: (() -> Void)? = nil) {
        self.onAddAccount = onAddAccount
    }

    var body: some View {
        List {
            #if os(iOS)
            Section {
                privacyHeroRow
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            #endif
            if !appState.certificatePinningActive {
                Section {
                    PinningDisabledNotice()
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
            accountsSection
            historySection
            preferencesSection
            appearanceSection
            // Extension point of the linked edition (empty in the free one).
            ContributionList(appState.edition.contributions(for: .settingsSections))
            aboutSection
        }
        #if os(macOS)
        .listStyle(.inset)
        #else
        .listStyle(.insetGrouped)
        #endif
        .navigationTitle(Text("settings.title", bundle: .main))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        #endif
    }

    #if os(iOS)
    private var privacyHeroRow: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.green.opacity(0.15))
                Image(systemName: "lock.shield.fill")
                    .fpFont(size: 17, weight: .semibold)
                    .foregroundStyle(Color.green)
            }
            .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(String(localized: "ios.tokens.stayOnDevice.title",
                            defaultValue: "Tokens stay on this device"))
                    .fpFont(size: 15, weight: .semibold)
                    .foregroundStyle(.primary)
                Text(String(localized: "ios.tokens.stayOnDevice.sub",
                            defaultValue: "Stored in Keychain · No backend · No tracking"))
                    .fpFont(size: 12)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(
            Color.green.opacity(0.10),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.green.opacity(0.2), lineWidth: 1)
        )
    }
    #endif

    private var accountsSection: some View {
        Section {
            NavigationLink {
                AccountsView(onAddAccount: onAddAccount)
            } label: {
                SettingsRow(
                    icon: "person.2.fill",
                    tint: .blue,
                    title: "settings.accounts"
                ) {
                    Text("\(appState.accounts.count)")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @State private var confirmClearHistory = false

    /// Purge history: open it, and clear it (U-4: "erasable in Settings").
    private var historySection: some View {
        Section {
            NavigationLink {
                PurgeHistoryView()
            } label: {
                SettingsRow(icon: "clock.arrow.circlepath", tint: FPColor.accent,
                            iconColor: FPColor.onAccent, title: "history.title") {
                    Text("\(appState.purgeHistory.events.count)")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Button(role: .destructive) {
                confirmClearHistory = true
            } label: {
                Text("history.clear", bundle: .main)
            }
            .disabled(appState.purgeHistory.events.isEmpty)
            .confirmationDialog(
                Text("history.clear.confirm.title", bundle: .main),
                isPresented: $confirmClearHistory,
                titleVisibility: .visible
            ) {
                Button(role: .destructive) {
                    appState.purgeHistory.clear()
                } label: {
                    Text("history.clear", bundle: .main)
                }
                Button(role: .cancel) {} label: {
                    Text("action.cancel", bundle: .main)
                }
            } message: {
                Text("history.clear.confirm.message", bundle: .main)
            }
        } footer: {
            Text("history.settings.footer", bundle: .main)
        }
    }

    private var preferencesSection: some View {
        Section {
            Toggle(isOn: $hapticsEnabled) {
                SettingsRow(icon: "waveform", tint: .red, title: "settings.haptics")
            }
            #if os(iOS)
            .tint(FPColor.accent)
            #endif
        } header: {
            Text("settings.section.preferences", bundle: .main)
        }
    }

    private var appearanceSection: some View {
        Section {
            Picker(selection: $colorSchemeRaw) {
                ForEach(AppColorSchemeOption.allCases) { option in
                    Text(option.displayName).tag(option.rawValue)
                }
            } label: {
                SettingsRow(icon: "circle.lefthalf.filled", tint: .purple,
                            title: LocalizedStringResource(
                                stringLiteral: String(localized: "settings.colorScheme",
                                                      defaultValue: "Appearance")))
            }
            .pickerStyle(.menu)

            #if os(iOS)
            // iOS has a per-app language setting; send people there instead
            // of keeping a second, app-internal switch that needs a relaunch.
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                SettingsRow(icon: "globe", tint: .teal,
                            title: LocalizedStringResource(
                                stringLiteral: String(localized: "settings.language",
                                                      defaultValue: "Language"))) {
                    Image(systemName: "arrow.up.forward.app")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(.primary)
            .accessibilityHint(Text("settings.language.systemHint", bundle: .main))
            #else
            Picker(selection: $languageCode) {
                ForEach(AppLanguageOption.supported) { lang in
                    Text(lang.displayName).tag(lang.id)
                }
            } label: {
                SettingsRow(icon: "globe", tint: .teal,
                            title: LocalizedStringResource(
                                stringLiteral: String(localized: "settings.language",
                                                      defaultValue: "Language")))
            }
            .pickerStyle(.menu)
            .onChange(of: languageCode) { _, new in
                AppLanguageApplier.apply(new)
            }
            #endif
        } header: {
            Text(String(localized: "settings.section.appearance",
                        defaultValue: "Appearance"))
        } footer: {
            #if os(iOS)
            Text("settings.language.systemFooter", bundle: .main)
            #else
            Text(String(localized: "settings.language.footer",
                        defaultValue: "Applies on next launch."))
            #endif
        }
    }

    private var aboutSection: some View {
        Section {
            NavigationLink {
                AboutView()
            } label: {
                SettingsRow(icon: "info.circle.fill", tint: .gray, title: "settings.about")
            }
        }
    }
}

struct SettingsRow<Trailing: View>: View {
    let icon: String
    let tint: Color
    /// Glyph colour on the tint. White by default; `FPColor.onAccent` on
    /// the brand orange (white there is 2.65:1).
    let iconColor: Color
    let title: LocalizedStringResource
    @ViewBuilder let trailing: () -> Trailing

    init(
        icon: String,
        tint: Color,
        iconColor: Color = .white,
        title: LocalizedStringResource,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.icon = icon
        self.tint = tint
        self.iconColor = iconColor
        self.title = title
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                #if os(iOS)
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(tint.gradient)
                    .frame(width: 32, height: 32)
                Image(systemName: icon)
                    .fpFont(size: 16, weight: .semibold)
                    .foregroundStyle(iconColor)
                #else
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(tint.gradient)
                    .frame(width: 28, height: 28)
                Image(systemName: icon)
                    .fpFont(size: 14, weight: .semibold)
                    .foregroundStyle(iconColor)
                #endif
            }
            Text(title)
                .font(.body)
                .foregroundStyle(.primary)
            Spacer()
            trailing()
        }
        .padding(.vertical, 2)
    }
}

struct AccountsView: View {
    @Environment(AppState.self) private var appState
    let onAddAccount: (() -> Void)?
    @State private var editing: StoredAccount?
    @State private var renameDraft: String = ""
    @State private var showRemoveError = false
    @State private var pendingRemoval: StoredAccount?

    var body: some View {
        List {
            Section {
                ForEach(appState.accounts) { account in
                    AccountRow(
                        account: account,
                        isActive: account.id == appState.activeAccount?.id,
                        onSelect: { appState.switchToAccount(account) },
                        onRename: {
                            editing = account
                            renameDraft = account.label
                        }
                    )
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            pendingRemoval = account
                        } label: {
                            Label {
                                Text("accounts.remove", bundle: .main)
                            } icon: {
                                Image(systemName: "trash")
                            }
                        }
                        Button {
                            editing = account
                            renameDraft = account.label
                        } label: {
                            Label {
                                Text("accounts.rename", bundle: .main)
                            } icon: {
                                Image(systemName: "pencil")
                            }
                        }
                        // System swipe actions always draw a white label.
                        .tint(FPColor.accentDeep)
                    }
                }
            } footer: {
                Text("accounts.footer", bundle: .main)
            }
            if let onAddAccount {
                Section {
                    Button {
                        onAddAccount()
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(FPColor.accent.gradient)
                                    .frame(width: 28, height: 28)
                                Image(systemName: "plus")
                                    .fpFont(size: 14, weight: .bold)
                                    .foregroundStyle(FPColor.onAccent)
                            }
                            .accessibilityHidden(true)
                            Text("accounts.add", bundle: .main)
                                .foregroundStyle(FPColor.accentText)
                                .fontWeight(.medium)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        #if os(macOS)
        .listStyle(.inset)
        #else
        .listStyle(.insetGrouped)
        #endif
        .navigationTitle(Text("settings.accounts", bundle: .main))
        .accountRemovalErrorAlert(isPresented: $showRemoveError)
        .accountRemovalConfirmation(pending: $pendingRemoval) { account in
            if !appState.removeAccountReportingFailure(account) {
                showRemoveError = true
            }
        }
        .alert(
            Text("accounts.rename", bundle: .main),
            isPresented: Binding(
                get: { editing != nil },
                set: { if !$0 { editing = nil } }
            ),
            presenting: editing
        ) { account in
            TextField(String(localized: "accounts.labelPlaceholder", defaultValue: "Label"), text: $renameDraft)
                #if os(iOS)
                .textInputAutocapitalization(.words)
                #endif
            Button {
                appState.renameAccount(account, to: renameDraft)
                editing = nil
            } label: {
                Text("action.done", bundle: .main)
            }
            Button(role: .cancel) {
                editing = nil
            } label: {
                Text("action.cancel", bundle: .main)
            }
        } message: { account in
            if let cfID = account.cloudflareAccountID {
                Text(cfID)
            }
        }
    }
}

private struct AccountRow: View {
    let account: StoredAccount
    let isActive: Bool
    let onSelect: () -> Void
    let onRename: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isActive ? FPColor.accent : Color.secondary.opacity(0.3))
                        .frame(width: 32, height: 32)
                    Image(systemName: "key.fill")
                        .fpFont(size: 14, weight: .semibold)
                        .foregroundStyle(isActive ? FPColor.onAccent : .white)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(account.label)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                        if isActive {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(FPColor.ok)
                                    .frame(width: 5, height: 5)
                                Text("accounts.active", bundle: .main)
                                    .fpFont(size: 10, weight: .semibold, design: .monospaced)
                                    .tracking(0.6)
                                    .foregroundStyle(FPColor.ok)
                                    .textCase(.uppercase)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(FPColor.ok.opacity(0.14), in: Capsule())
                        }
                    }
                    if let cfID = account.cloudflareAccountID {
                        Text(cfID)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Spacer()
                Button(action: onRename) {
                    Image(systemName: "pencil")
                        .fpFont(size: 13)
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("accounts.rename", bundle: .main))
            }
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .accessibilityAddTraits(isActive ? [.isSelected] : [])
    }
}

struct AboutView: View {
    var body: some View {
        List {
            Section {
                AboutHero()
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            Section {
                Link(destination: URL(string: "https://flarepurge.com")!) {
                    SettingsRow(icon: "safari.fill", tint: .blue, title: "prefs.about.website")
                }
                Link(destination: URL(string: "https://flarepurge.com")!) {
                    SettingsRow(icon: "envelope.fill", tint: .green, title: "prefs.about.support")
                }
            }

            Section {
                Link(destination: URL(string: "https://flarepurge.com/privacy.html")!) {
                    SettingsRow(icon: "hand.raised.fill", tint: .blue, title: "about.privacy")
                }
                Link(destination: URL(string: "https://flarepurge.com/terms.html")!) {
                    SettingsRow(icon: "doc.text.fill", tint: .gray, title: "about.terms")
                }
            } header: {
                Text("prefs.privacy.legal", bundle: .main)
            }

            Section {
                LegalCreditsBlock()
                    .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 2, trailing: 20))
                    .listRowBackground(Color.clear)
                Text("mac.about.madeWith", bundle: .main)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 8, trailing: 20))
                    .listRowBackground(Color.clear)
                Text("mac.about.disclaimer", bundle: .main)
                    .fpFont(size: 9, weight: .medium, design: .monospaced)
                    .tracking(1.0)
                    .foregroundStyle(.tertiary)
                    .textCase(.uppercase)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 16, trailing: 20))
                    .listRowBackground(Color.clear)
            }
        }
        #if os(macOS)
        .listStyle(.inset)
        #else
        .listStyle(.insetGrouped)
        #endif
        .navigationTitle(Text("settings.about", bundle: .main))
    }

}

struct AboutHero: View {
    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(FPColor.accentGlow)
                    .frame(width: 124, height: 124)
                    .blur(radius: 20)
                Image("AppIconPreview")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 104, height: 104)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(color: .black.opacity(0.18), radius: 10, x: 0, y: 4)
            }
            HStack(spacing: 0) {
                Text("Flare")
                    .font(.title2.weight(.bold))
                    // Wordmark (logotype): keeps the brand orange.
                    .foregroundStyle(FPColor.accent)
                Text("Purge")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.primary)
            }
            .tracking(-0.3)
            // A logotype: "Flare" stays on the left in right-to-left languages.
            .environment(\.layoutDirection, .leftToRight)
            Text(Bundle.main.displayVersion)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            Text("about.description", bundle: .main)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity)
    }
}

struct LegalCreditsBlock: View {
    var body: some View {
        VStack(spacing: 6) {
            Text(.init(copyrightMarkdown))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .tint(FPColor.accentText)
            Text(.init(ideaMarkdown))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .tint(FPColor.accentText)
        }
        .frame(maxWidth: .infinity)
    }

    private var copyrightMarkdown: String {
        let rights = String(localized: "about.rights", defaultValue: "All rights reserved.")
        return "© 2026 [Color Vivo Internet, SL](https://colorvivo.com). \(rights)"
    }

    private var ideaMarkdown: String {
        let prefix = String(localized: "about.ideaPrefix", defaultValue: "Idea by")
        return "\(prefix) [David Carrero](https://carrero.es)"
    }
}
