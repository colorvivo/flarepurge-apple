import SwiftUI
import CloudflareKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct ZoneTableRowItem: Identifiable, Hashable {
    let zone: Zone
    let isFavorite: Bool
    let lastPurge: Date?
    var id: String { zone.id }
    var name: String { zone.name }
    var status: String { zone.status }
    var accountName: String {
        guard let name = zone.accountName else { return "—" }
        // Strip "'s Account" / "User's Account" suffix that Cloudflare appends.
        if let range = name.range(of: "'s Account") {
            return String(name[..<range.lowerBound])
        }
        return name
    }
    /// Sort key: zones never purged go last in descending order.
    var lastPurgeSortKey: Date { lastPurge ?? .distantPast }
    var lastPurgeDescription: String {
        guard let lastPurge else { return "—" }
        return lastPurge.formatted(.relative(presentation: .numeric))
    }
}

struct ZoneTableView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.undoManager) private var undoManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var selectedZone: Zone?
    private var viewModel: ZoneListViewModel? { appState.activeZoneList }
    @State private var sortOrder: [KeyPathComparator<ZoneTableRowItem>] = [
        KeyPathComparator(\ZoneTableRowItem.name, order: .forward)
    ]
    @State private var searchText: String = ""
    @State private var showFavoritesOnly: Bool = false
    @State private var pendingAccountPurge: AccountPurgeTarget?
    @State private var accountFilterID: String?
    @State private var isRefreshingAll: Bool = false
    @State private var refreshToast: String?
    /// A URL from the search to purge in its zone (R1), and its result.
    @State private var urlPurge: URLPurgeRequest?
    @State private var urlPurgeFeedback: PurgeFeedback?
    @FocusState private var searchFocused: Bool
    /// The account whose rejected token is being replaced.
    @State private var tokenToReplace: StoredAccount?

    var body: some View {
        Group {
            if let viewModel {
                content(viewModel: viewModel)
                    // Reload on API account change — see ZoneListView for the rationale.
                    .task(id: appState.activeAccount?.id) {
                        selectedZone = nil
                        searchText = viewModel.searchText
                        await viewModel.loadIfNeeded()
                    }
            } else {
                ProgressView()
            }
        }
    }

    @ViewBuilder
    private func content(viewModel: ZoneListViewModel) -> some View {
        switch viewModel.state {
        case .idle, .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .empty:
            EmptyStateView(
                systemImage: "globe",
                title: "empty.zones.title",
                subtitle: "empty.zones.subtitle.activeOnly"
            )
        case .error(let message):
            VStack(spacing: 16) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text(message)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                if let account = rejectedTokenAccount(viewModel: viewModel) {
                    // Retrying cannot fix a token Cloudflare rejects.
                    Button("zoneList.replaceToken") { tokenToReplace = account }
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("action.retry") { Task { await viewModel.refresh() } }
                }
            }
            .padding()
            .sheet(item: $tokenToReplace) { account in
                ReplaceTokenSheet(account: account) {
                    Task { await viewModel.refresh() }
                }
            }
        case .loaded:
            tableContent(viewModel: viewModel)
        }
    }

    private func rejectedTokenAccount(viewModel: ZoneListViewModel) -> StoredAccount? {
        guard viewModel.tokenRejected, !appState.isDemoMode else { return nil }
        let id = viewModel.accountID ?? appState.activeAccount?.id
        return appState.accounts.first { $0.id == id }
    }

    @ViewBuilder
    private func tableContent(viewModel: ZoneListViewModel) -> some View {
        let items = sortedFilteredItems(viewModel: viewModel)
        #if os(macOS)
        VStack(alignment: .leading, spacing: 0) {
            ZoneTableHeader(
                searchText: Binding(
                    get: { searchText },
                    set: { new in
                        searchText = new
                        viewModel.searchText = new
                    }
                ),
                totalCount: viewModel.allZones.count,
                visibleCount: items.count,
                isFiltered: showFavoritesOnly || !searchText.isEmpty || accountFilterID != nil,
                searchFocused: $searchFocused
            )
            TokenExpiryBanner()
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            if let match = viewModel.urlMatch {
                let url = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                ZoneURLMatchCard(
                    match: match,
                    url: url,
                    onOpen: { selectedZone = $0 },
                    onPurgeURL: { zone in urlPurge = URLPurgeRequest(zone: zone, url: url) },
                    onSwitchAccount: { id in appState.switchToAccount(id: id, search: url) }
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
            zoneTable(items: items, viewModel: viewModel)
        }
        .overlay(alignment: .bottom) {
            if let urlPurgeFeedback {
                PurgeResultBanner(feedback: urlPurgeFeedback) { self.urlPurgeFeedback = nil }
                    .padding(.bottom, 16)
            }
        }
        // The Purge menu (⌘F, ⌘R, ⌘⌫, ⇧⌘P, ⌘1–9) acts on this table (U-5).
        .focusedSceneValue(\.zoneTableCommands, ZoneTableCommands(
            selectedZone: selectedZone,
            isSearchFocused: searchFocused,
            select: { zone in
                searchText = ""
                viewModel.searchText = ""
                showFavoritesOnly = false
                accountFilterID = nil
                selectedZone = zone
            },
            focusSearch: { searchFocused = true },
            reload: { Task { await refreshCurrent(viewModel: viewModel) } }
        ))
        #else
        zoneTable(items: items, viewModel: viewModel)
        #endif
    }

    @ViewBuilder
    private func zoneTable(items: [ZoneTableRowItem], viewModel: ZoneListViewModel) -> some View {
        Table(of: ZoneTableRowItem.self, selection: selectionBinding(), sortOrder: $sortOrder) {
            TableColumn(Text("zoneTable.name", bundle: .main), value: \.name) { row in
                HStack(spacing: 10) {
                    Button {
                        viewModel.toggleFavorite(row.zone, undoManager: undoManager)
                    } label: {
                        Image(systemName: row.isFavorite ? "star.fill" : "star")
                            .foregroundStyle(row.isFavorite ? FPColor.accentText : Color.secondary)
                            .fpFont(size: 13)
                            .frame(width: 18)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(row.isFavorite ? "zoneRow.a11y.removeFavorite" : "zoneRow.a11y.addFavorite", bundle: .main))
                    .help(Text(row.isFavorite ? "zoneRow.a11y.removeFavorite" : "zoneRow.a11y.addFavorite", bundle: .main))
                    Circle()
                        .fill(row.zone.isActive ? FPColor.ok : FPColor.warn)
                        .frame(width: 7, height: 7)
                        .help(ZoneStatusLabel.localized(row.status))
                        .accessibilityLabel(Text(ZoneStatusLabel.localized(row.status)))
                    Text(row.name)
                        .fpFont(size: 13, weight: row.isFavorite ? .semibold : .regular, design: .default)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    DevelopmentModeBadge(zone: row.zone)
                    // Not `.textSelection(.enabled)`: on the Mac a selectable
                    // text takes the mouse-down to start a text selection, so
                    // a click on the name never reached the table and the row
                    // was not selected. The name is copied from the row's
                    // context menu instead.
                }
                .padding(.vertical, 2)
            }
            .width(min: 260, ideal: 360)

            TableColumn(Text("zoneTable.account", bundle: .main), value: \.accountName) { row in
                HStack(spacing: 6) {
                    Circle()
                        .fill(FPColor.accent.opacity(0.6))
                        .frame(width: 5, height: 5)
                    Text(row.accountName)
                        .fpFont(size: 12)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .help(row.accountName)
            }
            .width(min: 120, ideal: 160, max: 220)

            TableColumn(Text("zoneTable.lastPurge", bundle: .main), value: \.lastPurgeSortKey) { row in
                Text(row.lastPurgeDescription)
                    .fpFont(size: 12, weight: .regular, design: .monospaced)
                    .foregroundStyle(.secondary)
            }
            .width(min: 90, ideal: 110, max: 140)
        } rows: {
            ForEach(items) { item in
                TableRow(item)
                    .contextMenu {
                        // These titles were plain English strings before 1.7.4.
                        Button {
                            viewModel.toggleFavorite(item.zone, undoManager: undoManager)
                        } label: {
                            Label {
                                Text(item.isFavorite ? "zoneRow.a11y.removeFavorite" : "zoneRow.a11y.addFavorite", bundle: .main)
                            } icon: {
                                Image(systemName: item.isFavorite ? "star.slash" : "star")
                            }
                        }
                        FavoriteMoveMenuItems(zone: item.zone, viewModel: viewModel, isFavorite: item.isFavorite)
                        Divider()
                        Button {
                            Self.copyToPasteboard(item.zone.name)
                        } label: {
                            Label(String(localized: "zoneTable.context.copyName", defaultValue: "Copy zone name"), systemImage: "doc.on.doc")
                        }
                        Button {
                            Self.copyToPasteboard(item.zone.id)
                        } label: {
                            Label(String(localized: "ios.zone.copyId", defaultValue: "Copy zone ID"), systemImage: "number")
                        }
                        Divider()
                        Button {
                            selectedZone = item.zone
                        } label: {
                            Label(String(localized: "zoneTable.context.openInInspector", defaultValue: "Open in inspector"), systemImage: "sidebar.trailing")
                        }
                    }
            }
        }
        #if os(macOS)
        .alternatingRowBackgrounds(.enabled)
        .tableStyle(.inset)
        #else
        .searchable(text: $searchText, prompt: Text("zoneList.searchPlaceholder", bundle: .main))
        .onChange(of: searchText) { _, new in
            viewModel.searchText = new
        }
        #endif
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                Toggle(isOn: $showFavoritesOnly) {
                    Label {
                        Text("zoneList.favorites", bundle: .main)
                    } icon: {
                        Image(systemName: showFavoritesOnly ? "star.fill" : "star")
                    }
                }
                .toggleStyle(.button)
                .help(Text("zoneList.filterFavorites", bundle: .main))

                #if os(macOS)
                accountFilterMenu(viewModel: viewModel)
                #endif

                bulkPurgeMenu(viewModel: viewModel)

                #if os(macOS)
                refreshMenu(viewModel: viewModel)
                #else
                Button {
                    Task { await viewModel.refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help(Text("action.refresh", bundle: .main))
                .accessibilityLabel(Text("action.refresh", bundle: .main))
                #endif
            }
        }
        #if os(macOS)
        .overlay(alignment: .top) {
            if let refreshToast {
                Text(refreshToast)
                    .fpFont(size: 12, weight: .medium)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .background(Color.black.opacity(0.75), in: Capsule())
                    .overlay(Capsule().strokeBorder(FPColor.border, lineWidth: 1))
                    .shadow(color: .black.opacity(0.3), radius: 10, x: 0, y: 4)
                    .padding(.top, 14)
                    .transition(FPTransition.moveOrFade(edge: .top, reduceMotion: reduceMotion))
            }
        }
        .fpAnimation(.spring(duration: 0.25), value: refreshToast)
        #endif
        .sheet(item: $pendingAccountPurge) { target in
            AccountPurgeSheet(target: target) {
                pendingAccountPurge = nil
            }
            .environment(appState)
        }
        .sheet(item: $urlPurge) { request in
            SelectivePurgeView(zone: request.zone, initialText: request.url) { outcome in
                urlPurge = nil
                if let result = PurgeFeedback.selective(outcome, zone: request.zone) {
                    urlPurgeFeedback = result
                    Announcer.announce(result.message)
                }
            }
            .environment(appState)
            .countsAsPurgeSheet()
        }
        .navigationTitle(Text("zoneList.title", bundle: .main))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    /// Bulk-purge menu shown in the toolbar. Exposes two destructive actions
    /// when they apply: purge all favorited zones across accounts, and purge
    /// every zone in a given Cloudflare account. Clear menu label so users
    /// know what it does at a glance.
    @ViewBuilder
    private func bulkPurgeMenu(viewModel: ZoneListViewModel) -> some View {
        let targets = viewModel.accountPurgeTargets
        // Every favorite, not only the ones matching the search: the item
        // says "all favorites".
        let favorites = viewModel.allFavorites
        let hasAny = !favorites.isEmpty || !targets.isEmpty

        if hasAny {
            Menu {
                if !favorites.isEmpty {
                    Button(role: .destructive) {
                        pendingAccountPurge = .allFavorites(favorites)
                    } label: {
                        Label(
                            String(
                                format: String(localized: "mac.bulk.favorites",
                                               defaultValue: "Purge all favorites (%lld)"),
                                favorites.count
                            ),
                            systemImage: "star.fill"
                        )
                    }

                    if !targets.isEmpty {
                        Divider()
                    }
                }
                if !targets.isEmpty {
                    Section(String(localized: "mac.bulk.byAccount",
                                   defaultValue: "Purge an entire account")) {
                        ForEach(targets) { target in
                            Button(role: .destructive) {
                                pendingAccountPurge = target
                            } label: {
                                Label(
                                    "\(target.name) (\(target.zones.count))",
                                    systemImage: "flame.fill"
                                )
                            }
                        }
                    }
                }
            } label: {
                Label {
                    Text("mac.bulk.menuLabel", bundle: .main)
                } icon: {
                    Image(systemName: "flame.circle.fill")
                }
            }
            .help(Text("mac.bulk.menuHelp", bundle: .main))
            .accessibilityLabel(Text("mac.bulk.menuLabel", bundle: .main))
        }
    }

    private static func copyToPasteboard(_ string: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        #else
        UIPasteboard.general.string = string
        #endif
    }

    private func selectionBinding() -> Binding<Zone.ID?> {
        Binding(
            get: { selectedZone?.id },
            set: { newID in
                guard let newID, let viewModel else {
                    selectedZone = nil
                    return
                }
                selectedZone = viewModel.allZones.first(where: { $0.id == newID })
            }
        )
    }

    private func sortedFilteredItems(viewModel: ZoneListViewModel) -> [ZoneTableRowItem] {
        var base: [ZoneTableRowItem] = viewModel.filteredZones.map {
            ZoneTableRowItem(zone: $0, isFavorite: viewModel.isFavorite($0), lastPurge: appState.purgeHistory.lastSuccessfulPurge(zoneID: $0.id))
        }
        let isSearching = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        // When actively searching, we show ALL matching zones regardless of
        // the favorites toggle — the search is a global command and scoping
        // it to favorites is confusing. Per user feedback on 1.6.0.
        if showFavoritesOnly && !isSearching {
            base = base.filter { $0.isFavorite }
        }
        if let accountFilterID, accountFilterID != "__all__" {
            base = base.filter { $0.zone.accountID == accountFilterID }
        }
        return base.sorted(using: sortOrder)
    }

    #if os(macOS)
    /// Refresh menu — replaces the silent single-button refresh. Shows
    /// what's being refreshed + a toast when done. Per 1.6.1 user feedback.
    @ViewBuilder
    private func refreshMenu(viewModel: ZoneListViewModel) -> some View {
        let accounts = appState.accounts
        Menu {
            Button {
                Task { await refreshCurrent(viewModel: viewModel) }
            } label: {
                Label {
                    if let name = appState.activeAccount?.label {
                        Text(String(
                            format: String(localized: "mac.refresh.current",
                                           defaultValue: "Reload %@"),
                            name
                        ))
                    } else {
                        Text(String(localized: "action.refresh",
                                    defaultValue: "Refresh"))
                    }
                } icon: {
                    Image(systemName: "arrow.clockwise")
                }
            }

            if accounts.count > 1 {
                Divider()
                Button {
                    Task { await refreshAllAccounts() }
                } label: {
                    Label {
                        Text(String(
                            format: String(localized: "mac.refresh.all",
                                           defaultValue: "Reload all accounts (%lld)"),
                            accounts.count
                        ))
                    } icon: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                }
                .disabled(isRefreshingAll)
                Section(String(localized: "mac.refresh.pickOne",
                               defaultValue: "Reload one")) {
                    ForEach(accounts) { account in
                        Button {
                            Task { await refreshSpecific(account: account) }
                        } label: {
                            Label {
                                Text(account.label)
                            } icon: {
                                Image(systemName: account.id == appState.activeAccount?.id
                                    ? "checkmark"
                                    : "person.crop.circle")
                            }
                        }
                    }
                }
            }
        } label: {
            if isRefreshingAll || viewModel.isRefreshing {
                ProgressView()
                    .controlSize(.small)
                    .tint(FPColor.accentText)
            } else {
                Image(systemName: "arrow.clockwise")
            }
        }
        .menuIndicator(.hidden)
        .help(Text(String(localized: "action.refresh", defaultValue: "Refresh")))
    }

    private func refreshCurrent(viewModel: ZoneListViewModel) async {
        let name = appState.activeAccount?.label ?? ""
        await viewModel.refresh()
        let toast = String(
            format: String(localized: "mac.refresh.toast.one",
                           defaultValue: "Reloaded %@"),
            name
        )
        showRefreshToast(toast)
    }

    /// Refreshes one account's zones without making it the active account
    /// (U-15): each account has its own zone list and token-bound service.
    private func refreshSpecific(account: StoredAccount) async {
        if account.id == appState.activeAccount?.id, let vm = viewModel {
            await refreshCurrent(viewModel: vm)
            return
        }
        await appState.zoneList(forAccountID: account.id).refresh()
        showRefreshToast(String(
            format: String(localized: "mac.refresh.toast.one",
                           defaultValue: "Reloaded %@"),
            account.label
        ))
    }

    private func refreshAllAccounts() async {
        guard !isRefreshingAll else { return }
        isRefreshingAll = true
        defer { isRefreshingAll = false }
        let accounts = appState.accounts
        await withTaskGroup(of: Void.self) { group in
            for account in accounts {
                let model = appState.zoneList(forAccountID: account.id)
                group.addTask { await model.refresh() }
            }
        }
        showRefreshToast(String(
            format: String(localized: "mac.refresh.toast.all",
                           defaultValue: "Reloaded %lld accounts"),
            accounts.count
        ))
    }

    private func showRefreshToast(_ text: String) {
        refreshToast = text
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            if refreshToast == text { refreshToast = nil }
        }
    }
    #endif

    #if os(macOS)
    @ViewBuilder
    private func accountFilterMenu(viewModel: ZoneListViewModel) -> some View {
        let accounts = viewModel.accountPurgeTargets
        if accounts.count > 1 {
            Menu {
                Button {
                    accountFilterID = nil
                } label: {
                    if accountFilterID == nil {
                        Label(
                            String(localized: "mac.zoneTable.filter.all",
                                   defaultValue: "All accounts"),
                            systemImage: "checkmark"
                        )
                    } else {
                        Text(String(localized: "mac.zoneTable.filter.all",
                                    defaultValue: "All accounts"))
                    }
                }
                Divider()
                ForEach(accounts) { target in
                    Button {
                        accountFilterID = target.id
                    } label: {
                        if accountFilterID == target.id {
                            Label("\(target.name) (\(target.zones.count))",
                                  systemImage: "checkmark")
                        } else {
                            Text("\(target.name) (\(target.zones.count))")
                        }
                    }
                }
            } label: {
                Label {
                    if let accountFilterID,
                       let name = accounts.first(where: { $0.id == accountFilterID })?.name {
                        Text(name)
                    } else {
                        Text(String(localized: "mac.zoneTable.filter.account",
                                    defaultValue: "Account"))
                    }
                } icon: {
                    Image(systemName: accountFilterID == nil
                        ? "line.3.horizontal.decrease.circle"
                        : "line.3.horizontal.decrease.circle.fill")
                }
            }
            .help(Text(String(localized: "mac.zoneTable.filter.accountHelp",
                              defaultValue: "Filter zones by Cloudflare account")))
        }
    }
    #endif
}

#if os(macOS)
/// Mock1-style header above the zones table: title + mono count/sort tag +
/// inline functional search bar (⌘F to focus). Search is wired directly to
/// the ViewModel.searchText binding — no fake placeholder anymore.
private struct ZoneTableHeader: View {
    @Binding var searchText: String
    let totalCount: Int
    let visibleCount: Int
    let isFiltered: Bool
    @FocusState.Binding var searchFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            MonoTag(text: String(localized: "zoneList.title",
                                 defaultValue: "Zones"))
                .padding(.bottom, 2)
            HStack(alignment: .firstTextBaseline) {
                Text("zoneList.title", bundle: .main)
                    .fpFont(size: 15, weight: .semibold)
                    .foregroundStyle(FPColor.text)
                Spacer()
                MonoTag(
                    text: countText,
                    size: 10,
                    color: FPColor.textMutedDim,
                    prefix: nil
                )
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .fpFont(size: 11, weight: .medium)
                    .foregroundStyle(FPColor.textMutedDim)
                TextField(
                    String(localized: "zoneList.searchHint",
                           defaultValue: "Filter zones or paste a URL…"),
                    text: $searchText
                )
                .textFieldStyle(.plain)
                .fpFont(size: 11.5)
                .foregroundStyle(FPColor.text)
                .focused($searchFocused)
                .onSubmit { searchFocused = false }
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                        searchFocused = false
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .fpFont(size: 11)
                            .foregroundStyle(FPColor.textMutedDim)
                    }
                    .buttonStyle(.plain)
                }
                Text("⌘F")
                    .fpFont(size: 10, design: .monospaced)
                    .foregroundStyle(FPColor.textMutedDim)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .overlay(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(FPColor.border, lineWidth: 1)
                    )
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(FPColor.panelSoft, in: RoundedRectangle(cornerRadius: FPRadius.sm, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: FPRadius.sm, style: .continuous)
                    .strokeBorder(searchFocused ? FPColor.accent.opacity(0.4) : FPColor.border, lineWidth: 1)
            )
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 10)
        .background(FPColor.bg)
        .overlay(
            Rectangle().frame(height: 1).foregroundStyle(FPColor.border),
            alignment: .bottom
        )
    }

    private var countText: String {
        let unit = String(localized: "ios.zones.count.unit", defaultValue: "zones")
        let sorted = String(localized: "mac.zoneTable.sortedAZ",
                            defaultValue: "sorted A–Z")
        if isFiltered {
            let of = String(localized: "mac.zoneTable.ofConnector",
                            defaultValue: "of")
            return "\(visibleCount) \(of) \(totalCount) \(unit) · \(sorted)"
        }
        return "\(totalCount) \(unit) · \(sorted)"
    }
}
#endif

private struct StatusTag: View {
    let active: Bool
    let label: String

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(active ? FPColor.ok : FPColor.warn)
                .frame(width: 6, height: 6)
            Text(label.capitalized)
                .fpFont(size: 11, weight: .medium)
                .foregroundStyle(active ? FPColor.ok : FPColor.warn)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
            (active ? FPColor.ok : FPColor.warn).opacity(0.14),
            in: Capsule()
        )
    }
}
