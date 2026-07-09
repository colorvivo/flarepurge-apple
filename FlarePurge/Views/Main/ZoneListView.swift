import SwiftUI
import CloudflareKit

struct ZoneListView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.layoutStyle) private var layoutStyle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewModel: ZoneListViewModel?
    @State private var quickPurgeTarget: Zone?
    @State private var pendingPurgeZone: Zone?
    @State private var pendingAccountPurge: AccountPurgeTarget?
    @State private var bulkRunning = false
    @State private var bulkMessage: String?

    @Binding private var externalSelection: Zone?
    private let usesExternalSelection: Bool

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
            if let viewModel {
                content(viewModel: viewModel)
                    // Reload whenever the active API account changes. Without the `id:`
                    // parameter the UI kept showing the previous account's zones after a
                    // switch — dangerous in a destructive app where the user could purge
                    // the wrong zone.
                    .task(id: appState.activeAccount?.id) {
                        externalSelection = nil
                        await viewModel.load()
                    }
            } else {
                ProgressView()
            }
        }
        .onAppear {
            if viewModel == nil {
                viewModel = ZoneListViewModel(appState: appState)
            }
        }
    }

    @ViewBuilder
    private func content(viewModel: ZoneListViewModel) -> some View {
        @Bindable var bindable = viewModel

        ZStack(alignment: .bottom) {
            listContent(viewModel: viewModel, searchBinding: $bindable.searchText)
            #if os(macOS)
            // iPad/Mac compact: preserve legacy trailing FAB. iOS compact uses
            // the floating bulk menu inside the tab bar instead — no FAB here.
            if layoutStyle == .compact, !viewModel.favorites.isEmpty {
                FavoritesFAB(count: viewModel.favorites.count, isRunning: bulkRunning) {
                    Task { await purgeAllFavorites(viewModel: viewModel) }
                }
                .padding(.trailing, 20)
                .padding(.bottom, 24)
                .transition(.scale.combined(with: .opacity))
            }
            #endif
            if let bulkMessage {
                BulkToast(message: bulkMessage)
                    .padding(.bottom, 170)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.3), value: viewModel.favorites.count)
        .animation(reduceMotion ? nil : .spring(duration: 0.3), value: bulkMessage)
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
                subtitle: "empty.zones.subtitle"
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
            if !viewModel.favorites.isEmpty {
                Section {
                    ForEach(viewModel.favorites) { zone in
                        zoneLink(zone: zone, viewModel: viewModel, isFavorite: true)
                    }
                } header: {
                    Text("zoneList.favorites", bundle: .main)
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
            if let label = viewModel.lastRefreshLabel {
                HStack(spacing: 4) {
                    Image(systemName: viewModel.isFromCache ? "clock.badge" : "clock")
                        .font(.scaled(size: 10))
                    Text(label)
                        .font(.scaled(size: 11))
                }
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
                .background(.bar)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text(label))
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                accountPurgeMenu(viewModel: viewModel)
            }
        }
        .sheet(item: $pendingAccountPurge) { target in
            AccountPurgeSheet(target: target) {
                pendingAccountPurge = nil
            }
            .environment(appState)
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
                // Header: big title + mono right-aligned count.
                HStack(alignment: .firstTextBaseline) {
                    Text("zoneList.title", bundle: .main)
                        .font(.scaled(size: 28, weight: .heavy))
                        .tracking(-0.8)
                        .foregroundStyle(.primary)
                    Spacer()
                    Text("\(viewModel.allZones.count) \(String(localized: "ios.zones.count.unit", defaultValue: "zones"))")
                        .font(.scaled(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.trailing, 2)
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)

                if let label = viewModel.lastRefreshLabel {
                    HStack(spacing: 4) {
                        Image(systemName: viewModel.isFromCache ? "clock.badge" : "clock")
                            .font(.scaled(size: 10))
                        Text(label)
                            .font(.scaled(size: 11))
                    }
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 16)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(Text(label))
                }

                // Inline search bar (always visible).
                IOSSearchBar(text: searchBinding, placeholder: "zoneList.searchPlaceholder")
                    .padding(.horizontal, 16)

                // Favorites section
                if !viewModel.favorites.isEmpty {
                    IOSOverline(text: String(localized: "zoneList.favorites",
                                             defaultValue: "Favorites"))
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

                // Bottom spacer for the floating tab bar + CTA overlap.
                Color.clear.frame(height: 160)
            }
        }
        .refreshable { await viewModel.refresh() }
        .scrollDismissesKeyboard(.interactively)
        .scrollContentBackground(.hidden)
        .background(Color(.systemBackground))
        .tint(FPColor.accent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $pendingAccountPurge) { target in
            AccountPurgeSheet(target: target) {
                pendingAccountPurge = nil
            }
            .environment(appState)
        }
        .navigationDestination(for: Zone.self) { zone in
            ZoneDetailView(zone: zone)
        }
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
                            .font(.scaled(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.scaled(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 20)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                IOSOverline(text: title)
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
                IOSGlobeIcon(size: 38, color: zone.isActive ? FPColor.iOS.green : FPColor.iOS.mutedDim)
                VStack(alignment: .leading, spacing: 2) {
                    Text(zone.name)
                        .font(.scaled(size: 16, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    HStack(spacing: 6) {
                        Text(ZoneStatusLabel.localized(zone.status))
                            .font(.scaled(size: 12, weight: .semibold))
                            .foregroundStyle(zone.isActive ? FPColor.iOS.green : FPColor.iOS.mutedDim)
                        if viewModel.hasMultipleAccounts, let account = zone.accountName {
                            Text("·").foregroundStyle(.tertiary)
                            Text(account)
                                .font(.scaled(size: 12))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
                Spacer(minLength: 6)
                Button {
                    viewModel.toggleFavorite(zone)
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
        .contextMenu {
            Button {
                viewModel.toggleFavorite(zone)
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
                        onToggleFavorite: { viewModel.toggleFavorite(zone) }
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
                        onToggleFavorite: { viewModel.toggleFavorite(zone) }
                    )
                }
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button {
                viewModel.toggleFavorite(zone)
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
            Button {
                Task { await viewModel.refresh() }
            } label: {
                Text("action.retry", bundle: .main)
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }

    /// Surfaces a transient result both visually (the toast) and audibly to
    /// VoiceOver, which otherwise gets no spoken feedback that a purge finished.
    private func showResult(_ message: String) {
        bulkMessage = message
        AccessibilityNotification.Announcement(message).post()
    }

    private func purgeSingle(zone: Zone) async {
        Haptic.mediumImpact.play()
        do {
            _ = try await appState.cacheService.purgeEverything(zoneID: zone.id)
            Haptic.success.play()
            showResult(String(localized: "purge.toast.single", defaultValue: "Purged \(zone.name)"))
            try? await Task.sleep(for: .seconds(3))
            bulkMessage = nil
        } catch {
            Haptic.error.play()
            showResult(error.localizedDescription)
            try? await Task.sleep(for: .seconds(4))
            bulkMessage = nil
        }
    }

    private func purgeAllFavorites(viewModel: ZoneListViewModel) async {
        guard !bulkRunning else { return }
        bulkRunning = true
        defer { bulkRunning = false }
        Haptic.mediumImpact.play()
        // Use the shared coordinator so concurrency stays capped at 8 (avoids
        // blowing through Cloudflare's 1200 req / 5 min rate limit when the user
        // has many favorites) and failures surface per-zone.
        let coordinator = BulkPurgeCoordinator(appState: appState)
        coordinator.prepare(zones: viewModel.favorites)
        await coordinator.run()
        Haptic.success.play()
        showResult(String(
            localized: "purge.toast.bulk",
            defaultValue: "\(coordinator.successCount) purged · \(coordinator.failureCount) failed"
        ))
        try? await Task.sleep(for: .seconds(3))
        bulkMessage = nil
    }
}

private struct FavoritesFAB: View {
    let count: Int
    let isRunning: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isRunning {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                } else {
                    Image(systemName: "flame.fill")
                        .font(.subheadline)
                }
                Text(
                    String(
                        localized: "purge.favorites.cta",
                        defaultValue: "Purge \(count) favorites"
                    )
                )
                .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(Color.accentColor, in: Capsule())
            .shadow(color: .black.opacity(0.2), radius: 12, x: 0, y: 6)
        }
        .buttonStyle(.plain)
        .disabled(isRunning)
    }
}

private struct BulkToast: View {
    let message: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
            Text(message)
                .font(.footnote.weight(.medium))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.15), radius: 10, x: 0, y: 4)
        .frame(maxWidth: .infinity)
    }
}
