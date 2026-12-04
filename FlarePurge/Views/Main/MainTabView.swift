import SwiftUI
import CloudflareKit
import EditionKit

struct MainTabView: View {
    @Environment(AppState.self) private var appState
    @State private var showAddAccount = false
    #if os(iOS)
    @State private var activeTab: IOSTabID = .zones
    #endif

    var body: some View {
        #if os(iOS)
        iosBody
        #else
        legacyBody
        #endif
    }

    #if os(iOS)
    /// System tab bar (U-17 / A-1): each tab keeps its own navigation stack,
    /// VoiceOver reads "tab, 1 of 3", and the zone list survives tab switches
    /// because it lives in AppState. The bulk-purge flame moved to the zone
    /// list header, next to the account pill.
    private var iosBody: some View {
        TabView(selection: $activeTab) {
            NavigationStack {
                ZoneListView()
            }
            .tabItem {
                Label {
                    Text("sidebar.zones", bundle: .main)
                } icon: {
                    Image(systemName: "globe")
                }
            }
            .tag(IOSTabID.zones)

            NavigationStack {
                PurgeHistoryView()
            }
            .tabItem {
                Label {
                    Text("sidebar.history", bundle: .main)
                } icon: {
                    Image(systemName: "clock.arrow.circlepath")
                }
            }
            .tag(IOSTabID.history)

            // Screens of the linked edition (none in the free edition).
            ForEach(appState.edition.contributions(for: .appDestinations)) { destination in
                if let launcher = destination.launcher {
                    NavigationStack {
                        destination.view
                    }
                    .tabItem {
                        Label {
                            Text(launcher.title)
                        } icon: {
                            Image(systemName: launcher.systemImage)
                        }
                    }
                    .tag(IOSTabID.edition(destination.id))
                }
            }

            NavigationStack {
                SettingsView(onAddAccount: { showAddAccount = true })
            }
            .tabItem {
                Label {
                    Text("sidebar.settings", bundle: .main)
                } icon: {
                    Image(systemName: "gearshape")
                }
            }
            .tag(IOSTabID.settings)
        }
        // AA contrast for the selected tab label (the brand orange is 2.65:1).
        .tint(FPColor.accentText)
        .sheet(isPresented: $showAddAccount) {
            AddAccountSheet(isPresented: $showAddAccount)
        }
    }

    #endif

    @ViewBuilder
    private var legacyBody: some View {
        TabView {
            NavigationStack {
                ZoneListView()
                    .toolbar {
                        ToolbarItem(placement: .automatic) {
                            AccountMenu(onAddAccount: { showAddAccount = true })
                        }
                    }
            }
            .tabItem {
                Label {
                    Text("sidebar.zones", bundle: .main)
                } icon: {
                    Image(systemName: "globe")
                }
            }

            NavigationStack {
                SettingsView(onAddAccount: { showAddAccount = true })
            }
            .tabItem {
                Label {
                    Text("sidebar.settings", bundle: .main)
                } icon: {
                    Image(systemName: "gearshape")
                }
            }
        }
        .sheet(isPresented: $showAddAccount) {
            AddAccountSheet(isPresented: $showAddAccount)
        }
    }
}

struct AccountMenu: View {
    @Environment(AppState.self) private var appState
    let onAddAccount: () -> Void
    var onOpenSwitcher: (() -> Void)?

    var body: some View {
        #if os(iOS)
        if let active = appState.activeAccount {
            IOSAccountPill(name: active.label) {
                onOpenSwitcher?()
            }
        } else {
            Button(action: onAddAccount) {
                Label {
                    Text("accounts.add", bundle: .main)
                } icon: {
                    Image(systemName: "plus.circle.fill")
                }
            }
        }
        #else
        Menu {
            if !appState.accounts.isEmpty {
                Section {
                    ForEach(appState.accounts) { account in
                        Button {
                            appState.switchToAccount(account)
                        } label: {
                            if account.id == appState.activeAccount?.id {
                                Label(account.label, systemImage: "checkmark")
                            } else {
                                Text(account.label)
                            }
                        }
                    }
                }
            }
            Section {
                Button {
                    onAddAccount()
                } label: {
                    Label {
                        Text("accounts.add", bundle: .main)
                    } icon: {
                        Image(systemName: "plus")
                    }
                }
            }
        } label: {
            if let active = appState.activeAccount {
                AccountIndicator(account: active, onTap: nil)
            } else {
                Label {
                    Text("settings.accounts", bundle: .main)
                } icon: {
                    Image(systemName: "person.crop.circle")
                }
            }
        }
        #endif
    }
}

struct AddAccountSheet: View {
    @Binding var isPresented: Bool
    @Environment(AppState.self) private var appState

    var body: some View {
        #if os(iOS)
        AddAPIKeyIOSView(appState: appState) {
            isPresented = false
        }
        #else
        NavigationStack {
            TokenWizardView(
                appState: appState,
                startAt: .pasteToken,
                onCompleted: { isPresented = false }
            )
            .padding(20)
            .background(FPColor.bg)
            .navigationTitle(Text("accounts.add", bundle: .main))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        isPresented = false
                    } label: {
                        Text("action.cancel", bundle: .main)
                    }
                }
            }
        }
        #endif
    }
}

/// Enter a new token for an account whose token Cloudflare rejects
/// (revoked, deleted, expired). The account keeps its label, favorites and
/// history.
struct ReplaceTokenSheet: View {
    let account: StoredAccount
    let onCompleted: () -> Void
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        #if os(iOS)
        AddAPIKeyIOSView(appState: appState, replacing: account) {
            onCompleted()
        }
        #else
        NavigationStack {
            TokenWizardView(
                appState: appState,
                startAt: .pasteToken,
                replacing: account,
                onCompleted: {
                    dismiss()
                    onCompleted()
                }
            )
            .padding(20)
            .background(FPColor.bg)
            .navigationTitle(Text(String(localized: "accounts.replaceToken.title",
                                         defaultValue: "New token for “\(account.label)”")))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text("action.cancel", bundle: .main)
                    }
                }
            }
        }
        #endif
    }
}
