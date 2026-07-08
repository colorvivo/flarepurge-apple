import SwiftUI
import CloudflareKit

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
            accountsSection
            preferencesSection
            appearanceSection
            aboutSection
            #if os(iOS)
            Section {
                Color.clear.frame(height: 120)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            #endif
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
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.green)
            }
            .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(String(localized: "ios.tokens.stayOnDevice.title",
                            defaultValue: "Tokens stay on this device"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(String(localized: "ios.tokens.stayOnDevice.sub",
                            defaultValue: "Stored in Keychain · No backend · No tracking"))
                    .font(.system(size: 12))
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

    private var preferencesSection: some View {
        Section {
            Toggle(isOn: $hapticsEnabled) {
                SettingsRow(icon: "waveform", tint: .red, title: "settings.haptics")
            }
            #if os(iOS)
            .tint(Color.orange)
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
        } header: {
            Text(String(localized: "settings.section.appearance",
                        defaultValue: "Appearance"))
        } footer: {
            Text(String(localized: "settings.language.footer",
                        defaultValue: "Applies on next launch."))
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
    let title: LocalizedStringResource
    @ViewBuilder let trailing: () -> Trailing

    init(
        icon: String,
        tint: Color,
        title: LocalizedStringResource,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.icon = icon
        self.tint = tint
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
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                #else
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(tint.gradient)
                    .frame(width: 28, height: 28)
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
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
                            appState.removeAccount(account)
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
                        .tint(.accentColor)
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
                                    .fill(Color.accentColor.gradient)
                                    .frame(width: 28, height: 28)
                                Image(systemName: "plus")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                            Text("accounts.add", bundle: .main)
                                .foregroundStyle(Color.accentColor)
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
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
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
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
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
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("accounts.rename", bundle: .main))
            }
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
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
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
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
                    .foregroundStyle(FPColor.accent)
                Text("Purge")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.primary)
            }
            .tracking(-0.3)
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
                .tint(.accentColor)
            Text(.init(ideaMarkdown))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .tint(.accentColor)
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
