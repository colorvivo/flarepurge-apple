#if os(macOS)
import SwiftUI
import CloudflareKit

struct PreferencesView: View {
    @Environment(AppState.self) private var appState

    enum Tab: String, Hashable, CaseIterable {
        case general
        case accounts

        var title: LocalizedStringResource {
            switch self {
            case .general: return "prefs.general"
            case .accounts: return "settings.accounts"
            }
        }

        var systemImage: String {
            switch self {
            case .general: return "gearshape"
            case .accounts: return "key.fill"
            }
        }
    }

    @State private var selected: Tab = .general
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $selected) {
                GeneralPane()
                    .tabItem {
                        Label {
                            Text(Tab.general.title)
                        } icon: {
                            Image(systemName: Tab.general.systemImage)
                        }
                    }
                    .tag(Tab.general)

                AccountsPane()
                    .tabItem {
                        Label {
                            Text(Tab.accounts.title)
                        } icon: {
                            Image(systemName: Tab.accounts.systemImage)
                        }
                    }
                    .tag(Tab.accounts)
            }
            .frame(width: 560, height: 420)
            .scenePadding()

            Divider()

            HStack {
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Text("action.done", bundle: .main)
                        .frame(minWidth: 60)
                }
                .keyboardShortcut(.defaultAction)
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .frame(width: 560)
    }
}

// MARK: - General

private struct GeneralPane: View {
    @AppStorage("flarepurge.haptics", store: UserDefaults(suiteName: Constants.Storage.preferencesSuiteName))
    private var hapticsEnabled: Bool = true

    @AppStorage("flarepurge.colorScheme", store: UserDefaults(suiteName: Constants.Storage.preferencesSuiteName))
    private var colorSchemeRaw: String = AppColorSchemeOption.system.rawValue

    @AppStorage("flarepurge.language", store: UserDefaults(suiteName: Constants.Storage.preferencesSuiteName))
    private var languageCode: String = "system"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                // Header
                VStack(alignment: .leading, spacing: 8) {
                    MonoTag(text: String(localized: "prefs.general", defaultValue: "General"))
                    Text(String(localized: "prefs.general", defaultValue: "General"))
                        .font(.system(size: 22, weight: .semibold))
                        .tracking(-0.44)
                        .foregroundStyle(FPColor.text)
                }

                // Appearance section
                VStack(alignment: .leading, spacing: 10) {
                    MonoTag(text: String(localized: "settings.section.appearance",
                                         defaultValue: "Appearance"),
                            size: 10, color: FPColor.textMutedDim, prefix: nil)
                    SettingsCard {
                        SettingRow(
                            label: "settings.colorScheme",
                            sub: "prefs.appearance.footer",
                            first: true
                        ) {
                            FPSelectChip(
                                selection: $colorSchemeRaw,
                                options: AppColorSchemeOption.allCases.map { ($0.rawValue, $0.displayName) }
                            )
                        }
                        SettingRow(
                            label: "settings.language",
                            sub: "settings.language.footer"
                        ) {
                            FPSelectChip(
                                selection: $languageCode,
                                options: AppLanguageOption.supported.map { ($0.id, $0.displayName) }
                            )
                            .onChange(of: languageCode) { _, new in
                                AppLanguageApplier.apply(new)
                            }
                        }
                    }
                }

                // Feedback section
                VStack(alignment: .leading, spacing: 10) {
                    MonoTag(text: String(localized: "mac.settings.feedback",
                                         defaultValue: "Feedback"),
                            size: 10, color: FPColor.textMutedDim, prefix: nil)
                    SettingsCard {
                        SettingRow(
                            label: "settings.haptics",
                            sub: "prefs.haptics.footer",
                            first: true
                        ) {
                            FPToggle(isOn: $hapticsEnabled)
                        }
                    }
                }
            }
            .padding(24)
        }
        .background(FPColor.bg)
    }
}

// MARK: - Accounts

private struct AccountsPane: View {
    @Environment(AppState.self) private var appState
    @State private var showAddAccount = false
    @State private var editing: StoredAccount?
    @State private var renameDraft = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                // Header (§ API Accounts)
                VStack(alignment: .leading, spacing: 8) {
                    MonoTag(text: String(
                        format: String(localized: "mac.settings.apiAccountsCount",
                                       defaultValue: "API Accounts · %lld"),
                        appState.accounts.count
                    ))
                    Text(String(localized: "settings.accounts", defaultValue: "API Accounts"))
                        .font(.system(size: 22, weight: .semibold))
                        .tracking(-0.44)
                        .foregroundStyle(FPColor.text)
                    Text(String(localized: "mac.accounts.subtitle",
                                defaultValue: "Add one token per Cloudflare account. All stored in Keychain."))
                        .font(.system(size: 12))
                        .foregroundStyle(FPColor.textMuted)
                }

                // Account cards
                VStack(spacing: 10) {
                    ForEach(appState.accounts) { account in
                        AccountRowMac(
                            account: account,
                            isActive: account.id == appState.activeAccount?.id,
                            onSelect: { appState.switchToAccount(account) },
                            onRename: {
                                editing = account
                                renameDraft = account.label
                            },
                            onRemove: { appState.removeAccount(account) }
                        )
                    }

                    // + Add API key (dashed)
                    Button {
                        showAddAccount = true
                    } label: {
                        HStack(spacing: 10) {
                            Text("+")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(FPColor.accent)
                            Text("accounts.add", bundle: .main)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(FPColor.accent)
                            Spacer()
                            Text(String(localized: "mac.accounts.addHint",
                                        defaultValue: "opens dash.cloudflare.com"))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(FPColor.textMuted)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(FPColor.accent.opacity(0.03), in: RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous)
                                .strokeBorder(FPColor.accent.opacity(0.33), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(24)
        }
        .background(FPColor.bg)
        .sheet(isPresented: $showAddAccount) {
            AddAccountSheet(isPresented: $showAddAccount)
                .frame(minWidth: 500, minHeight: 520)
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

private struct AccountRowMac: View {
    let account: StoredAccount
    let isActive: Bool
    let onSelect: () -> Void
    let onRename: () -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Top row: dot + label + status pill + menu
            HStack(spacing: 10) {
                Circle()
                    .fill(isActive ? FPColor.accent : FPColor.info)
                    .frame(width: 8, height: 8)
                Text(account.label)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(FPColor.text)
                if isActive {
                    FPStatusPill(color: FPColor.ok, label: "Active")
                }
                Spacer()
                Menu {
                    Button {
                        onSelect()
                    } label: {
                        Label {
                            Text("accounts.makeActive", bundle: .main)
                        } icon: {
                            Image(systemName: "checkmark.circle")
                        }
                    }
                    .disabled(isActive)
                    Button(action: onRename) {
                        Label {
                            Text("accounts.rename", bundle: .main)
                        } icon: {
                            Image(systemName: "pencil")
                        }
                    }
                    Divider()
                    Button(role: .destructive, action: onRemove) {
                        Label {
                            Text("accounts.remove", bundle: .main)
                        } icon: {
                            Image(systemName: "trash")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(FPColor.textMuted)
                        .frame(width: 24, height: 20)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }

            // Meta grid: scope / token / storage
            HStack(alignment: .top, spacing: 16) {
                metaCell(
                    label: "Scope",
                    value: account.cloudflareAccountID ?? "—",
                    mono: true
                )
                metaCell(
                    label: "Token",
                    value: "•••• •••• \(String(account.id.suffix(4)))",
                    mono: true
                )
                VStack(alignment: .leading, spacing: 4) {
                    MonoTag(text: String(localized: "mac.account.meta.storage",
                                         defaultValue: "Storage"),
                            size: 9, color: FPColor.textMutedDim, prefix: nil)
                    HStack(spacing: 5) {
                        Text("✓").foregroundStyle(FPColor.ok)
                        Text(String(localized: "mac.about.spec.storage.value",
                                    defaultValue: "Keychain · device-local"))
                            .font(.system(size: 12))
                            .foregroundStyle(FPColor.textDim)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
        .background(FPColor.panel)
        .clipShape(RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous)
                .strokeBorder(isActive ? FPColor.accent.opacity(0.35) : FPColor.border, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { onSelect() }
    }

    @ViewBuilder
    private func metaCell(label: String, value: String, mono: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            MonoTag(text: label, size: 9, color: FPColor.textMutedDim, prefix: nil)
            Text(value)
                .font(mono ? .system(size: 12, design: .monospaced) : .system(size: 12))
                .foregroundStyle(FPColor.textDim)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#endif
