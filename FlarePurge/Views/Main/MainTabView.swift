import SwiftUI
import CloudflareKit

struct MainTabView: View {
    @Environment(AppState.self) private var appState
    @State private var showAddAccount = false
    #if os(iOS)
    @State private var activeTab: IOSTabID = .zones
    @State private var showAccountSwitcher = false
    @State private var pendingAccountPurge: AccountPurgeTarget?
    @State private var bulkPurgeTargets: [AccountPurgeTarget] = []
    @State private var favorites: [Zone] = []
    @State private var bulkRunning = false
    @State private var bulkMessage: String?
    #endif

    var body: some View {
        #if os(iOS)
        iosBody
        #else
        legacyBody
        #endif
    }

    #if os(iOS)
    @ViewBuilder
    private var iosBody: some View {
        ZStack(alignment: .bottom) {
            FPColor.iOS.bg.ignoresSafeArea()

            Group {
                switch activeTab {
                case .zones:
                    NavigationStack {
                        ZoneListView()
                            .toolbar {
                                ToolbarItem(placement: .topBarTrailing) {
                                    AccountMenu(
                                        onAddAccount: { showAddAccount = true },
                                        onOpenSwitcher: { showAccountSwitcher = true }
                                    )
                                }
                            }
                    }
                case .settings:
                    NavigationStack {
                        SettingsView(onAddAccount: { showAddAccount = true })
                    }
                }
            }
            // Reserve room for the floating tab bar so Lists/ScrollViews
            // don't hide their last rows behind it. Tab bar capsule is ~60pt
            // + 18pt bottom padding + home indicator safe area ≈ 110pt total.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Color.clear.frame(height: 110)
            }

            IOSFloatingTabBar(active: $activeTab) {
                bulkMenuContent
            }
            .padding(.horizontal, 48)
            .padding(.bottom, 18)

            if let bulkMessage {
                HStack(spacing: 8) {
                    Image(systemName: bulkRunning ? "hourglass" : "checkmark.circle.fill")
                        .foregroundStyle(bulkRunning ? FPColor.iOS.muted : FPColor.iOS.green)
                    Text(bulkMessage)
                        .font(.scaled(size: 13, weight: .medium))
                        .foregroundStyle(FPColor.iOS.text)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, in: Capsule())
                .background(FPColor.iOS.bgElev.opacity(0.9), in: Capsule())
                .overlay(Capsule().strokeBorder(FPColor.iOS.border, lineWidth: 1))
                .shadow(color: .black.opacity(0.25), radius: 10, x: 0, y: 4)
                .padding(.bottom, 100)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.3), value: bulkMessage)
        .sheet(isPresented: $showAddAccount) {
            AddAccountSheet(isPresented: $showAddAccount)
        }
        .sheet(isPresented: $showAccountSwitcher) {
            AccountSwitcherSheet(onAddAccount: { showAddAccount = true })
        }
        .sheet(item: $pendingAccountPurge) { target in
            AccountPurgeSheet(target: target) {
                pendingAccountPurge = nil
            }
            .environment(appState)
        }
    }

    @ViewBuilder
    private var bulkMenuContent: some View {
        let targets = iosBulkTargets()
        let favs = iosFavorites()

        if !favs.isEmpty {
            Button(role: .destructive) {
                let favName = String(localized: "mac.bulk.favoritesTarget",
                                     defaultValue: "All favorites")
                pendingAccountPurge = AccountPurgeTarget(
                    id: "__favorites__",
                    name: favName,
                    zones: favs
                )
                Haptic.warning.play()
            } label: {
                Label {
                    Text(String(
                        format: String(localized: "mac.bulk.favorites",
                                       defaultValue: "Purge all favorites (%lld)"),
                        favs.count
                    ))
                } icon: {
                    Image(systemName: "star.fill")
                }
            }
        }

        if !targets.isEmpty {
            if !favs.isEmpty {
                Divider()
            }
            Section {
                ForEach(targets) { target in
                    Button(role: .destructive) {
                        pendingAccountPurge = target
                        Haptic.warning.play()
                    } label: {
                        Label {
                            Text("\(target.name) (\(target.zones.count))")
                        } icon: {
                            Image(systemName: "flame.fill")
                        }
                    }
                }
            } header: {
                Text(String(localized: "mac.bulk.byAccount",
                            defaultValue: "Purge an entire account"))
            }
        }

        if favs.isEmpty && targets.isEmpty {
            Text(String(localized: "ios.bulk.emptyMenu",
                        defaultValue: "Open Zones to load accounts first"))
        }
    }

    private func iosFavorites() -> [Zone] {
        guard let accountID = appState.activeAccount?.id else { return [] }
        guard let cached = appState.zoneCache.load(accountID: accountID) else { return [] }
        let favIDs = appState.favoritesRepository.currentIDs()
        return cached.zones.filter { favIDs.contains($0.id) }
    }

    private func iosBulkTargets() -> [AccountPurgeTarget] {
        guard let accountID = appState.activeAccount?.id else { return [] }
        guard let cached = appState.zoneCache.load(accountID: accountID) else { return [] }
        var buckets: [String: (name: String, zones: [Zone])] = [:]
        for zone in cached.zones {
            let id = zone.accountID ?? "__unknown__"
            let name = zone.accountName ?? zone.accountID ?? ""
            if buckets[id] == nil {
                buckets[id] = (name: name, zones: [])
            }
            buckets[id]?.zones.append(zone)
        }
        return buckets
            .map { AccountPurgeTarget(id: $0.key, name: $0.value.name, zones: $0.value.zones) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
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
