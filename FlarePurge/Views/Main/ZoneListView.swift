import SwiftUI
import CloudflareKit

struct ZoneListView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.layoutStyle) private var layoutStyle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.undoManager) private var undoManager
    @State private var quickPurgeTarget: Zone?
    @State private var pendingPurgeZone: Zone?
    @State private var pendingAccountPurge: AccountPurgeTarget?
    @State private var feedback: PurgeFeedback?
    /// A URL from the search to purge in its zone (R1).
    @State private var urlPurge: URLPurgeRequest?
    /// The account whose rejected token is being replaced.
    @State private var tokenToReplace: StoredAccount?
    #if os(iOS)
    @State private var showAccountSwitcher = false
    @State private var showAddAccount = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    #endif

    @Binding private var externalSelection: Zone?
    private let usesExternalSelection: Bool

    /// The zone list lives in AppState, one per account, so every screen
    /// (tab bar bulk menu, Mac commands, menu bar extra) shares it and it
    /// survives tab and account switches (UX audit 2026-12, U-17 / P-1).
    init(selectedZone: Binding<Zone?>? = nil) {
        if let binding = selectedZone {
            self._externalSelection = binding
            self.usesExternalSelection = true
        } else {
            self._externalSelection = .constant(nil)
            self.usesExternalSelection = false
        }
    }

    var body: some View {
        Group {
            if let viewModel = appState.activeZoneList {
                content(viewModel: viewModel)
                    // Follow the active API account: each account has its own
                    // model, so a switch never shows the previous account's
                    // zones (dangerous in a destructive app).
                    .task(id: appState.activeAccount?.id) {
                        externalSelection = nil
                        await viewModel.loadIfNeeded()
                    }
            } else {
                ProgressView()
            }
        }
        .purgeWaitInset(.screen)
    }

    @ViewBuilder
    private func content(viewModel: ZoneListViewModel) -> some View {
        @Bindable var bindable = viewModel

        ZStack(alignment: .bottom) {
            listContent(viewModel: viewModel, searchBinding: $bindable.searchText)
            #if os(macOS)
            // iPad/Mac compact: preserve legacy trailing FAB. iOS compact uses
            // the floating bulk menu inside the tab bar instead — no FAB here.
            if layoutStyle == .compact, !viewModel.allFavorites.isEmpty {
                // Same confirmation as every other "purge all favorites" entry
                // point: the sheet lists every favorite (not only the ones
                // matching the search), Esc cancels and only ⌘⌫ purges, never
                // Return. It used to purge on the click.
                FavoritesFAB(count: viewModel.allFavorites.count) {
                    pendingAccountPurge = .allFavorites(viewModel.allFavorites)
                    Haptic.warning.play()
                }
                .padding(.trailing, 20)
                .padding(.bottom, 24)
                .transition(FPTransition.scaleOrFade(reduceMotion: reduceMotion))
            }
            #endif
            if let feedback {
                PurgeResultBanner(feedback: feedback) { self.feedback = nil }
                    .padding(.bottom, 16)
                    .transition(FPTransition.moveOrFade(edge: .bottom, reduceMotion: reduceMotion))
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.3), value: viewModel.favorites.count)
        .animation(reduceMotion ? nil : .spring(duration: 0.3), value: feedback)
        .sheet(item: $urlPurge) { request in
            SelectivePurgeView(zone: request.zone, initialText: request.url) { outcome in
                urlPurge = nil
                if let result = PurgeFeedback.selective(outcome, zone: request.zone) {
                    showResult(result)
                    Announcer.announce(result.message)
                }
            }
            .environment(appState)
            .presentationDetents([.large])
            .countsAsPurgeSheet()
        }
        // One sheet for every bulk purge of this screen (toolbar account menu,
        // iPhone flame menu, Mac compact button), whatever list is showing.
        .sheet(item: $pendingAccountPurge) { target in
            AccountPurgeSheet(target: target) {
                pendingAccountPurge = nil
            }
            .environment(appState)
        }
        .alert(
            confirmTitle,
            isPresented: Binding(
                get: { pendingPurgeZone != nil },
                set: { if !$0 { pendingPurgeZone = nil } }
            ),
            presenting: pendingPurgeZone
        ) { zone in
            Button(role: .destructive) {
                let target = zone
                pendingPurgeZone = nil
                Task { await purgeSingle(zone: target) }
            } label: {
                Text("zoneDetail.purgeEverything.cta", bundle: .main)
            }
            Button(role: .cancel) {
                pendingPurgeZone = nil
            } label: {
                Text("action.cancel", bundle: .main)
            }
        } message: { _ in
            Text("purgeConfirm.body", bundle: .main)
        }
    }

    private var confirmTitle: LocalizedStringResource {
        LocalizedStringResource(
            "purgeConfirm.title",
            defaultValue: "Purge \(pendingPurgeZone?.name ?? "")?"
        )
    }

    @ViewBuilder
    private func listContent(viewModel: ZoneListViewModel, searchBinding: Binding<String>) -> some View {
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
            errorView(message: message, viewModel: viewModel)
        case .loaded:
            loadedList(viewModel: viewModel, searchBinding: searchBinding)
        }
    }

    @ViewBuilder
    private func loadedList(viewModel: ZoneListViewModel, searchBinding: Binding<String>) -> some View {
        #if os(iOS)
        if layoutStyle == .compact {
            iosLoadedList(viewModel: viewModel, searchBinding: searchBinding)
        } else {
            legacyLoadedList(viewModel: viewModel, searchBinding: searchBinding)
        }
        #else
        legacyLoadedList(viewModel: viewModel, searchBinding: searchBinding)
        #endif
    }

    @ViewBuilder
    private func legacyLoadedList(viewModel: ZoneListViewModel, searchBinding: Binding<String>) -> some View {
        List {
            if viewModel.urlMatch != nil {
                Section {
                    urlMatchCard(viewModel: viewModel)
                        .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                }
            }
            if !viewModel.favorites.isEmpty {
                Section {
                    ForEach(viewModel.favorites) { zone in
                        zoneLink(zone: zone, viewModel: viewModel, isFavorite: true)
                    }
                } header: {
                    Text("zoneList.favorites", bundle: .main)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            ForEach(viewModel.nonFavoriteGroups) { group in
                accountSection(group: group, viewModel: viewModel)
            }
        }
        .searchable(text: searchBinding, prompt: Text("zoneList.searchPlaceholder", bundle: .main))
        .refreshable { await viewModel.refresh() }
        .navigationTitle(Text("zoneList.title", bundle: .main))
        .safeAreaInset(edge: .top, spacing: 0) {
            if viewModel.lastRefreshAt != nil || appState.activeTokenDaysLeft() != nil {
                VStack(alignment: .leading, spacing: 6) {
                    TokenExpiryBanner()
                    if viewModel.lastRefreshAt != nil {
                        RefreshStamp(viewModel: viewModel)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
                .background(.bar)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                accountPurgeMenu(viewModel: viewModel)
            }
        }
        .navigationDestination(for: Zone.self) { zone in
            ZoneDetailView(zone: zone)
        }
    }

    #if os(iOS)
    /// iPhone-native layout matching `ios-01-zones.png`: big title + mono count,
    /// inline custom search bar, "FAVORITES" overline + card container, account
    /// groups as collapsible cards. No native `.searchable` (search is visible
    /// and always anchored under the title).
    @ViewBuilder
    private func iosLoadedList(viewModel: ZoneListViewModel, searchBinding: Binding<String>) -> some View {
        ScrollView {
            // Lazy: account groups (and their rows) below the fold aren't built
            // until scrolled near, so first layout cost stays flat as the zone
            // count grows. The Mac/iPad path already uses a native (lazy) List.
            LazyVStack(alignment: .leading, spacing: 12) {
                // Header: big title, then the bulk-purge flame and the
                // account pill (they lived in the old custom tab bar).
                // Stacks vertically at accessibility sizes (A-2).
                let headerLayout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                    : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
                headerLayout {
                    Text("zoneList.title", bundle: .main)
                        .fpFont(size: 28, weight: .heavy)
                        .tracking(-0.8)
                        .foregroundStyle(.primary)
                        .accessibilityAddTraits(.isHeader)
                    if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    HStack(spacing: 10) {
                        bulkPurgeMenu(viewModel: viewModel)
                        AccountMenu(
                            onAddAccount: { showAddAccount = true },
                            onOpenSwitcher: { showAccountSwitcher = true }
                        )
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)

                let metaLayout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(spacing: 6))
                metaLayout {
                    Text("\(viewModel.allZones.count) \(String(localized: "ios.zones.count.unit", defaultValue: "zones"))")
                        .fpFont(size: 11, design: dynamicTypeSize.isAccessibilitySize ? .default : .monospaced)
                        .foregroundStyle(.secondary)
                    if viewModel.lastRefreshAt != nil {
                        if !dynamicTypeSize.isAccessibilitySize {
                            Text(verbatim: "·").foregroundStyle(.secondary).accessibilityHidden(true)
                        }
                        RefreshStamp(viewModel: viewModel)
                    }
                    if appState.networkStatus == .offline {
                        Label {
                            Text("network.offline", bundle: .main)
                        } icon: {
                            Image(systemName: "wifi.slash")
                        }
                        .fpFont(size: 11, weight: .semibold)
                        .foregroundStyle(FPColor.err)
                    }
                }
                .padding(.horizontal, 16)

                TokenExpiryBanner()
                    .padding(.horizontal, 16)

                // Inline search bar (always visible).
                IOSSearchBar(text: searchBinding, placeholder: "zoneList.searchPlaceholder")
                    .padding(.horizontal, 16)

                urlMatchCard(viewModel: viewModel)
                    .padding(.horizontal, 16)

                // Favorites section
                if !viewModel.favorites.isEmpty {
                    IOSOverline(text: String(localized: "zoneList.favorites",
                                             defaultValue: "Favorites"))
                        .accessibilityAddTraits(.isHeader)
                        .padding(.horizontal, 20)
                        .padding(.top, 10)

                    IOSCard(padding: 0) {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(viewModel.favorites.enumerated()), id: \.element.id) { index, zone in
                                iosZoneRow(
                                    zone: zone,
                                    viewModel: viewModel,
                                    isFavorite: true,
                                    showDivider: index < viewModel.favorites.count - 1
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }

                // Account groups
                ForEach(viewModel.nonFavoriteGroups) { group in
                    iosAccountGroup(group: group, viewModel: viewModel)
                }

                Color.clear.frame(height: 24)
            }
        }
        .refreshable { await viewModel.refresh() }
        .scrollDismissesKeyboard(.interactively)
        .scrollContentBackground(.hidden)
        .background(Color(.systemBackground))
        .tint(FPColor.accentText)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showAddAccount) {
            AddAccountSheet(isPresented: $showAddAccount)
        }
        .sheet(isPresented: $showAccountSwitcher) {
            AccountSwitcherSheet(onAddAccount: { showAddAccount = true })
        }
        .navigationDestination(for: Zone.self) { zone in
            ZoneDetailView(zone: zone)
        }
    }

    /// Bulk purge: all favorites, or every zone of one Cloudflare account.
    private func bulkPurgeMenu(viewModel: ZoneListViewModel) -> some View {
        Menu {
            let targets = viewModel.accountPurgeTargets
            let favs = viewModel.allFavorites
            if !favs.isEmpty {
                Button(role: .destructive) {
                    pendingAccountPurge = .allFavorites(favs)
                    Haptic.warning.play()
                } label: {
                    Label {
                        Text(String(format: String(localized: "mac.bulk.favorites",
                                                   defaultValue: "Purge all favorites (%lld)"),
                                    favs.count))
                    } icon: {
                        Image(systemName: "star.fill")
                    }
                }
            }
            if !targets.isEmpty {
                Section {
                    ForEach(targets) { target in
                        Button(role: .destructive) {
                            pendingAccountPurge = target
                            Haptic.warning.play()
                        } label: {
                            Label {
                                Text(verbatim: "\(target.name) (\(target.zones.count))")
                            } icon: {
                                Image(systemName: "flame.fill")
                            }
                        }
                    }
                } header: {
                    Text("mac.bulk.byAccount", bundle: .main)
                }
            }
        } label: {
            Image(systemName: "flame.fill")
                .fpFont(size: 17, weight: .bold)
                .foregroundStyle(FPColor.onAccent)
                .padding(10)
                .frame(minWidth: 44, minHeight: 44)
                .background(FPColor.iOS.accent, in: Circle())
        }
        .menuOrder(.fixed)
        .disabled(viewModel.allZones.isEmpty)
        .accessibilityLabel(Text("ios.bulk.a11y", bundle: .main))
        .accessibilityInputLabels([Text("ios.bulk.a11y", bundle: .main),
                                   Text("mac.bulk.favoritesTarget", bundle: .main)])
    }

    @ViewBuilder
    private func iosAccountGroup(
        group: ZoneListViewModel.AccountGroup,
        viewModel: ZoneListViewModel
    ) -> some View {
        let isExpanded = viewModel.expandedAccountIDs.contains(group.id)
        let title = group.name.isEmpty
            ? String(localized: "zoneList.allZones", defaultValue: "All zones")
            : group.name

        VStack(alignment: .leading, spacing: 8) {
            if viewModel.hasMultipleAccounts {
                Button {
                    viewModel.toggleExpanded(accountID: group.id)
                } label: {
                    HStack(spacing: 8) {
                        IOSOverline(text: title)
                        Spacer()
                        Text("\(group.zones.count)")
                            .fpFont(size: 11, design: .monospaced)
                            .foregroundStyle(.secondary)
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .fpFont(size: 10, weight: .bold)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 20)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // One element: "colorvivo, 12 zones, header, expanded" (A-6).
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(title))
                .accessibilityValue(Text(String(
                    format: String(localized: "a11y.group.value",
                                   defaultValue: "%1$lld zones, %2$@"),
                    group.zones.count,
                    isExpanded
                        ? String(localized: "a11y.expanded", defaultValue: "expanded")
                        : String(localized: "a11y.collapsed", defaultValue: "collapsed")
                )))
                .accessibilityAddTraits(.isHeader)
            } else {
                IOSOverline(text: title)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 20)
            }

            if isExpanded || !viewModel.hasMultipleAccounts {
                IOSCard(padding: 0) {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(group.zones.enumerated()), id: \.element.id) { index, zone in
                            iosZoneRow(
                                zone: zone,
                                viewModel: viewModel,
                                isFavorite: viewModel.isFavorite(zone),
                                showDivider: index < group.zones.count - 1
                            )
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.top, 6)
    }

    @ViewBuilder
    private func iosZoneRow(
        zone: Zone,
        viewModel: ZoneListViewModel,
        isFavorite: Bool,
        showDivider: Bool
    ) -> some View {
        NavigationLink(value: zone) {
            HStack(spacing: 12) {
                // At accessibility sizes the globe goes: the domain needs the width.
                if !dynamicTypeSize.isAccessibilitySize {
                    IOSGlobeIcon(size: 38, color: zone.isActive ? FPColor.iOS.green : FPColor.iOS.mutedDim)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(zone.name)
                        .fpFont(size: 16, weight: .bold)
                        .foregroundStyle(.primary)
                        .criticalText()
                    let metaLayout = dynamicTypeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                        : AnyLayout(HStackLayout(spacing: 6))
                    metaLayout {
                        Text(ZoneStatusLabel.localized(zone.status))
                            .fpFont(size: 12, weight: .semibold)
                            .foregroundStyle(zone.isActive ? FPColor.iOS.green : FPColor.iOS.mutedDim)
                        DevelopmentModeBadge(zone: zone)
                        if viewModel.hasMultipleAccounts, let account = zone.accountName {
                            if !dynamicTypeSize.isAccessibilitySize {
                                Text(verbatim: "·").foregroundStyle(.tertiary).accessibilityHidden(true)
                            }
                            Text(account)
                                .fpFont(size: 12)
                                .foregroundStyle(.secondary)
                                .axLineLimit()
                        }
                    }
                }
                Spacer(minLength: 6)
                Button {
                    viewModel.toggleFavorite(zone, undoManager: undoManager)
                    Haptic.lightSelection.play()
                } label: {
                    IOSStarIcon(filled: isFavorite, size: 22)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(
                    isFavorite
                        ? "zoneRow.a11y.removeFavorite"
                        : "zoneRow.a11y.addFavorite",
                    bundle: .main
                ))
                IOSChevron(color: FPColor.iOS.mutedDim, size: 14)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .overlay(alignment: .bottom) {
                if showDivider {
                    Rectangle()
                        .fill(FPColor.iOS.borderSoft)
                        .frame(height: 0.5)
                        .padding(.leading, 64)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // One VoiceOver element per row (A-7): the star used to be a button
        // nested inside the link. Its action, the reorder and the long-press
        // actions are exposed as accessibility actions instead.
        .accessibilityElement(children: .combine)
        .accessibilityValue(isFavorite ? Text("favorites.a11y.value", bundle: .main) : Text(verbatim: ""))
        .accessibilityAction(named: Text(isFavorite ? "zoneRow.a11y.removeFavorite" : "zoneRow.a11y.addFavorite", bundle: .main)) {
            viewModel.toggleFavorite(zone, undoManager: undoManager)
        }
        .modifier(FavoriteMoveAccessibilityActions(zone: zone, viewModel: viewModel, isFavorite: isFavorite))
        .accessibilityAction(named: Text("zoneDetail.purgeEverything.cta", bundle: .main)) {
            pendingPurgeZone = zone
        }
        .accessibilityAction(named: Text("ios.zone.copyId", bundle: .main)) {
            UIPasteboard.general.string = zone.id
        }
        .contextMenu {
            Button {
                viewModel.toggleFavorite(zone, undoManager: undoManager)
            } label: {
                Label(
                    isFavorite
                        ? String(localized: "zoneRow.a11y.removeFavorite",
                                 defaultValue: "Remove from favorites")
                        : String(localized: "zoneRow.a11y.addFavorite",
                                 defaultValue: "Add to favorites"),
                    systemImage: isFavorite ? "star.slash" : "star"
                )
            }
            FavoriteMoveMenuItems(zone: zone, viewModel: viewModel, isFavorite: isFavorite)
            Button(role: .destructive) {
                pendingPurgeZone = zone
                Haptic.warning.play()
            } label: {
                Label {
                    Text("zoneDetail.purgeEverything.cta", bundle: .main)
                } icon: {
                    Image(systemName: "flame.fill")
                }
            }
            Button {
                UIPasteboard.general.string = zone.id
                Haptic.success.play()
            } label: {
                Label(
                    String(localized: "ios.zone.copyId", defaultValue: "Copy zone ID"),
                    systemImage: "doc.on.doc"
                )
            }
        }
    }
    #endif

    @ViewBuilder
    private func accountPurgeMenu(viewModel: ZoneListViewModel) -> some View {
        let targets = viewModel.accountPurgeTargets
        if targets.count == 1, let only = targets.first {
            Button {
                pendingAccountPurge = only
            } label: {
                Image(systemName: "building.2")
            }
            .accessibilityLabel(Text(String(
                format: String(localized: "accountPurge.menuOne",
                               defaultValue: "Purge all zones in %@"),
                only.name
            )))
            .help(String(
                format: String(localized: "accountPurge.menuOne",
                               defaultValue: "Purge all zones in %@"),
                only.name
            ))
        } else if targets.count > 1 {
            Menu {
                ForEach(targets) { target in
                    Button(role: .destructive) {
                        pendingAccountPurge = target
                    } label: {
                        Label("\(target.name) (\(target.zones.count))",
                              systemImage: "flame.fill")
                    }
                }
            } label: {
                Image(systemName: "building.2")
            }
            .accessibilityLabel(Text(String(localized: "accountPurge.menuMany",
                                            defaultValue: "Purge a Cloudflare account")))
            .help(String(localized: "accountPurge.menuMany",
                         defaultValue: "Purge a Cloudflare account"))
        }
    }

    @ViewBuilder
    private func zoneLink(zone: Zone, viewModel: ZoneListViewModel, isFavorite: Bool) -> some View {
        Group {
            if usesExternalSelection {
                Button {
                    externalSelection = zone
                } label: {
                    ZoneRow(
                        zone: zone,
                        showsAccountName: viewModel.hasMultipleAccounts,
                        isFavorite: isFavorite,
                        onToggleFavorite: { viewModel.toggleFavorite(zone, undoManager: undoManager) }
                    )
                    .padding(.vertical, 2)
                    .background(
                        externalSelection?.id == zone.id
                            ? Color.accentColor.opacity(0.12)
                            : Color.clear,
                        in: RoundedRectangle(cornerRadius: 6)
                    )
                }
                .buttonStyle(.plain)
            } else {
                NavigationLink(value: zone) {
                    ZoneRow(
                        zone: zone,
                        showsAccountName: viewModel.hasMultipleAccounts,
                        isFavorite: isFavorite,
                        onToggleFavorite: { viewModel.toggleFavorite(zone, undoManager: undoManager) }
                    )
                }
            }
        }
        .modifier(FavoriteMoveAccessibilityActions(zone: zone, viewModel: viewModel, isFavorite: isFavorite))
        .contextMenu {
            Button {
                viewModel.toggleFavorite(zone, undoManager: undoManager)
            } label: {
                Label {
                    Text(isFavorite ? "zoneRow.a11y.removeFavorite" : "zoneRow.a11y.addFavorite", bundle: .main)
                } icon: {
                    Image(systemName: isFavorite ? "star.slash" : "star")
                }
            }
            FavoriteMoveMenuItems(zone: zone, viewModel: viewModel, isFavorite: isFavorite)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button {
                viewModel.toggleFavorite(zone, undoManager: undoManager)
            } label: {
                Label {
                    Text(
                        isFavorite
                            ? "zoneRow.a11y.removeFavorite"
                            : "zoneRow.a11y.addFavorite",
                        bundle: .main
                    )
                } icon: {
                    Image(systemName: isFavorite ? "star.slash" : "star")
                }
            }
            .tint(.yellow)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                pendingPurgeZone = zone
                Haptic.warning.play()
            } label: {
                Label {
                    Text("zoneDetail.purgeEverything.cta", bundle: .main)
                } icon: {
                    Image(systemName: "flame.fill")
                }
            }
        }
    }

    @ViewBuilder
    private func accountSection(group: ZoneListViewModel.AccountGroup, viewModel: ZoneListViewModel) -> some View {
        if viewModel.hasMultipleAccounts {
            Section {
                if viewModel.expandedAccountIDs.contains(group.id) {
                    ForEach(group.zones) { zone in
                        zoneLink(zone: zone, viewModel: viewModel, isFavorite: viewModel.isFavorite(zone))
                    }
                }
            } header: {
                Button {
                    viewModel.toggleExpanded(accountID: group.id)
                } label: {
                    HStack {
                        Image(systemName: viewModel.expandedAccountIDs.contains(group.id) ? "chevron.down" : "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(group.name.isEmpty ? NSLocalizedString("zoneList.allZones", comment: "") : group.name)
                            .font(.footnote.weight(.semibold))
                        Spacer()
                        Text("\(group.zones.count)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } else {
            Section {
                ForEach(group.zones) { zone in
                    zoneLink(zone: zone, viewModel: viewModel, isFavorite: viewModel.isFavorite(zone))
                }
            } header: {
                Text("zoneList.allZones", bundle: .main)
            }
        }
    }

    @ViewBuilder
    private func errorView(message: String, viewModel: ZoneListViewModel) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle.fill")
                .resizable()
                .scaledToFit()
                .frame(width: 48, height: 48)
                .foregroundStyle(.secondary)
            Text(message)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            if let account = rejectedTokenAccount(viewModel: viewModel) {
                // Retrying cannot fix a token Cloudflare rejects.
                Button {
                    tokenToReplace = account
                } label: {
                    Text("zoneList.replaceToken", bundle: .main)
                }
                .buttonStyle(.fpBrand)
            } else {
                Button {
                    Task { await viewModel.refresh() }
                } label: {
                    Text("action.retry", bundle: .main)
                }
                .buttonStyle(.fpBrand)
            }
        }
        .padding()
        .sheet(item: $tokenToReplace) { account in
            ReplaceTokenSheet(account: account) {
                Task { await viewModel.refresh() }
            }
        }
    }

    private func rejectedTokenAccount(viewModel: ZoneListViewModel) -> StoredAccount? {
        guard viewModel.tokenRejected, !appState.isDemoMode else { return nil }
        let id = viewModel.accountID ?? appState.activeAccount?.id
        return appState.accounts.first { $0.id == id }
    }

    /// Surfaces a result both visually (the banner, until dismissed) and
    /// audibly to VoiceOver, which otherwise gets no spoken feedback.
    private func showResult(_ result: PurgeFeedback) {
        feedback = result
        Announcer.announce(result.message)
    }

    /// The zone of a URL pasted in the search (R1), with open and purge.
    @ViewBuilder
    private func urlMatchCard(viewModel: ZoneListViewModel) -> some View {
        if let match = viewModel.urlMatch {
            let url = viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            ZoneURLMatchCard(
                match: match,
                url: url,
                onOpen: usesExternalSelection ? { externalSelection = $0 } : nil,
                onPurgeURL: { zone in urlPurge = URLPurgeRequest(zone: zone, url: url) },
                onSwitchAccount: { id in appState.switchToAccount(id: id, search: url) }
            )
        }
    }

    private func purgeSingle(zone: Zone) async {
        Haptic.mediumImpact.play()
        feedback = nil
        do {
            _ = try await appState.cacheService.purgeEverything(zoneID: zone.id)
            Haptic.success.play()
            showResult(PurgeFeedback(
                kind: .success,
                message: String(localized: "purge.toast.single", defaultValue: "Purged \(zone.name)")
            ))
        } catch CloudflareAPIError.cancelled {
            // Stopped while waiting out the rate limit: the user's choice, not an error.
            Announcer.announce(String(localized: "purge.stopped", defaultValue: "Stopped. Nothing was purged."))
        } catch {
            Haptic.error.play()
            let reason = ErrorDisplay.userMessage(for: error, operation: "zoneList.purgeSingle")
            showResult(PurgeFeedback(
                kind: .failure,
                message: String(localized: "purge.toast.singleFailed",
                                defaultValue: "Couldn't purge \(zone.name): \(reason)")
            ))
        }
    }
}

/// Opens the "purge all favorites" confirmation; never purges by itself.
private struct FavoritesFAB: View {
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "flame.fill")
                    .font(.subheadline)
                Text(
                    String(
                        localized: "purge.favorites.cta",
                        defaultValue: "Purge \(count) favorites"
                    )
                )
                .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(FPColor.onAccent)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(FPColor.accent, in: Capsule())
            .shadow(color: .black.opacity(0.2), radius: 12, x: 0, y: 6)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("favoritesFAB")
    }
}

/// "Updated just now" under the title. Ticks once a minute on its own (U-12).
struct RefreshStamp: View {
    let viewModel: ZoneListViewModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            if let label = viewModel.lastRefreshLabel(now: context.date) {
                HStack(spacing: 4) {
                    Image(systemName: viewModel.isFromCache ? "clock.badge" : "clock")
                        .fpFont(size: 10)
                        .accessibilityHidden(true)
                    Text(label)
                        .fpFont(size: 11)
                }
                // .secondary, not .tertiary: 1.7:1 was unreadable (A-8).
                .foregroundStyle(.secondary)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// "Move up" / "Move down" for a favorite, in context menus. Nothing for
/// zones that aren't favorites. The order drives the favorites section and,
/// later, the ⌘1–9 shortcuts on Mac.
struct FavoriteMoveMenuItems: View {
    let zone: Zone
    let viewModel: ZoneListViewModel
    let isFavorite: Bool

    var body: some View {
        if isFavorite {
            if viewModel.canMoveFavorite(zone, by: -1) {
                Button {
                    viewModel.moveFavorite(zone, by: -1)
                } label: {
                    Label {
                        Text("favorites.moveUp", bundle: .main)
                    } icon: {
                        Image(systemName: "arrow.up")
                    }
                }
            }
            if viewModel.canMoveFavorite(zone, by: 1) {
                Button {
                    viewModel.moveFavorite(zone, by: 1)
                } label: {
                    Label {
                        Text("favorites.moveDown", bundle: .main)
                    } icon: {
                        Image(systemName: "arrow.down")
                    }
                }
            }
        }
    }
}

/// The same moves as VoiceOver actions on the row.
struct FavoriteMoveAccessibilityActions: ViewModifier {
    let zone: Zone
    let viewModel: ZoneListViewModel
    let isFavorite: Bool

    func body(content: Content) -> some View {
        content
            .accessibilityActions {
                if isFavorite && viewModel.canMoveFavorite(zone, by: -1) {
                    Button {
                        viewModel.moveFavorite(zone, by: -1)
                    } label: {
                        Text("favorites.moveUp", bundle: .main)
                    }
                }
                if isFavorite && viewModel.canMoveFavorite(zone, by: 1) {
                    Button {
                        viewModel.moveFavorite(zone, by: 1)
                    } label: {
                        Text("favorites.moveDown", bundle: .main)
                    }
                }
            }
    }
}
