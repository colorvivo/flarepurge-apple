import SwiftUI
import CloudflareKit
import EditionKit

struct ZoneDetailView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let zone: Zone

    @State private var showPurgeEverythingSheet = false
    @State private var showSelectivePurgeSheet = false
    /// The purge mode added by the edition (`Slot.purgeModes`) whose sheet
    /// is open, by contribution ID.
    @State private var openPurgeMode: OpenPurgeMode?
    /// The zone insight added by the edition (`Slot.zoneInsights`) whose
    /// sheet is open, by contribution ID.
    @State private var openInsight: OpenPurgeMode?
    @State private var purgeState: PurgeState = .idle
    /// Last successful purge from the persistent history (U-4), so it is
    /// still there after leaving the screen or relaunching.
    private var lastPurgeAt: Date? { appState.purgeHistory.lastSuccessfulPurge(zoneID: zone.id) }

    enum PurgeState: Equatable {
        case idle
        case running
        case success(String, kind: Kind)
        case failure(String)

        enum Kind: Equatable {
            case everything
            case selective(count: Int)
        }

        var successDescription: String {
            switch self {
            case .success(_, .everything):
                return String(localized: "mac.purge.toast.everything",
                              defaultValue: "Entire cache purged")
            case .success(_, .selective(let count)):
                if count > 0 {
                    let base = String(localized: "mac.purge.toast.selective",
                                      defaultValue: "Selective cache purged")
                    return "\(base) · \(count)"
                }
                return String(localized: "mac.purge.toast.selective",
                              defaultValue: "Selective cache purged")
            default:
                return String(localized: "purge.success", defaultValue: "Cache purged")
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                heroCard
                // While Development Mode is on, a purge shows nothing (V1).
                DevelopmentModeNotice(zone: zone)
                if purgeState != .idle {
                    purgeResultCard
                        .transition(.asymmetric(
                            insertion: FPTransition.scaleOrFade(reduceMotion: reduceMotion),
                            removal: .opacity
                        ))
                }
                actionsSection
                insightsSection
                OpenInCloudflareLink(zone: zone)
                #if os(iOS)
                recentPurgesSection
                #endif
            }
            .padding(20)
        }
        .purgeWaitInset(.screen)
        .animation(reduceMotion ? nil : .spring(duration: 0.3), value: purgeState)
        .background(backgroundStyle)
        #if os(macOS)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            MacStatusBar()
        }
        #endif
        .navigationTitle(Text(zone.name))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .sheet(isPresented: $showPurgeEverythingSheet) {
            PurgeConfirmView(
                zone: zone,
                onConfirm: {
                    showPurgeEverythingSheet = false
                    Task { await performPurgeEverything() }
                },
                onCancel: { showPurgeEverythingSheet = false }
            )
            // At accessibility text sizes the medium detent cut the title and
            // pushed Cancel off screen (A-3): open straight at large there.
            .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
            .presentationDragIndicator(.visible)
            .countsAsPurgeSheet()
        }
        .sheet(item: $openPurgeMode) { mode in
            if let contribution = purgeModes.first(where: { $0.id == mode.id }) {
                contribution.view
                    .presentationDetents([.large])
                    .countsAsPurgeSheet()
            }
        }
        .sheet(item: $openInsight) { insight in
            if let contribution = insights.first(where: { $0.id == insight.id }) {
                contribution.view
                    .presentationDetents([.large])
            }
        }
        .sheet(isPresented: $showSelectivePurgeSheet) {
            SelectivePurgeView(
                zone: zone,
                onFinished: { outcome in
                    showSelectivePurgeSheet = false
                    apply(outcome: outcome)
                }
            )
            .presentationDetents([.large])
            .countsAsPurgeSheet()
        }
        // Menu commands (Purge menu, ⌘1–9, menu bar extra) ask for a purge
        // through AppState; the detail shows the same confirmation as a click.
        .onAppear { handle(appState.zoneCommand) }
        .onChange(of: appState.zoneCommand) { _, request in handle(request) }
    }

    private func handle(_ request: ZoneCommandRequest?) {
        guard let request, request.zoneID == zone.id else { return }
        appState.zoneCommand = nil
        guard !request.isStale else { return }
        guard !showPurgeEverythingSheet, !showSelectivePurgeSheet, openPurgeMode == nil, openInsight == nil else { return }
        switch request.action {
        case .purgeEverything: showPurgeEverythingSheet = true
        case .selectivePurge: showSelectivePurgeSheet = true
        }
    }

    /// Read-only information about this zone from the linked edition (none
    /// in the free edition).
    private var insights: [Contribution] {
        appState.edition.contributions(for: .zoneInsights, context: slotContext)
    }

    private var slotContext: SlotContext {
        SlotContext(zone: ZoneReference(
            id: zone.id,
            name: zone.name,
            accountID: appState.activeAccount?.id,
            planName: zone.planName
        ))
    }

    /// Edition insight cards, styled like the purge actions. Nothing at all
    /// when the edition adds none.
    @ViewBuilder
    private var insightsSection: some View {
        let insights = self.insights
        if !insights.isEmpty {
            VStack(spacing: 12) {
                ForEach(insights) { insight in
                    if let launcher = insight.launcher {
                        #if os(macOS)
                        PurgeActionCard(
                            variant: .neutral,
                            icon: launcher.systemImage,
                            title: launcher.title,
                            subtitle: launcher.subtitle,
                            ctaLabel: launcher.actionLabel,
                            action: { openInsight = OpenPurgeMode(id: insight.id) }
                        )
                        #else
                        IOSActionCard(
                            icon: launcher.systemImage,
                            iconColor: FPColor.iOS.accentText,
                            title: launcher.title,
                            subtitle: launcher.subtitle,
                            action: { openInsight = OpenPurgeMode(id: insight.id) }
                        )
                        #endif
                    }
                }
                ContributionList(insights)
            }
        }
    }

    /// Extra purge modes of the linked edition for this zone (none in the
    /// free edition).
    private var purgeModes: [Contribution] {
        appState.edition.contributions(for: .purgeModes, context: slotContext)
    }

    private var backgroundStyle: some ShapeStyle {
        #if os(macOS)
        AnyShapeStyle(.background)
        #else
        AnyShapeStyle(Color(.systemGroupedBackground))
        #endif
    }

    @ViewBuilder
    private var heroCard: some View {
        #if os(macOS)
        macHeroCard
        #else
        iosHeroCard
        #endif
    }

    #if os(macOS)
    @ViewBuilder
    private var macHeroCard: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text(zone.name)
                        .fpFont(size: 30, weight: .semibold)
                        .tracking(-0.75)
                        .foregroundStyle(FPColor.text)
                        .textSelection(.enabled)
                    FPStatusPill(
                        color: zone.isActive ? FPColor.ok : FPColor.warn,
                        label: ZoneStatusLabel.localized(zone.status)
                    )
                    MonoTag(
                        text: String(
                            format: String(localized: "mac.zoneDetail.zoneIdLabel",
                                           defaultValue: "Zone ID · %@"),
                            zone.id
                        ),
                        size: 11,
                        color: FPColor.textMutedDim,
                        prefix: nil
                    )
                    .textSelection(.enabled)
                    Spacer(minLength: 0)
                    FavoriteStarButton(zone: zone, size: 18)
                }
                if let accountName = zone.accountName {
                    Text(String(format: String(
                        localized: "mac.zoneDetail.accountOwned",
                        defaultValue: "%@'s Account"
                    ), accountName))
                        .fpFont(size: 12)
                        .foregroundStyle(FPColor.textMuted)
                }
            }

            zoneMetadataRow

            if let lastPurgeAt {
                HStack(spacing: 6) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.footnote)
                        .foregroundStyle(FPColor.textMuted)
                    Text(
                        String(
                            localized: "zoneDetail.lastPurge",
                            defaultValue: "Last purge: \(lastPurgeAt.formatted(date: .abbreviated, time: .shortened))"
                        )
                    )
                    .font(.footnote)
                    .foregroundStyle(FPColor.textMuted)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var zoneMetadataRow: some View {
        HStack(alignment: .top, spacing: 20) {
            macMetaCell(
                label: String(localized: "mac.zone.meta.account", defaultValue: "Account"),
                value: zone.accountName ?? "—"
            )
            macMetaCell(
                label: String(localized: "mac.zone.meta.nameservers", defaultValue: "Name servers"),
                value: zone.nameServersShort,
                mono: true
            )
            macMetaCell(
                label: String(localized: "mac.zone.meta.type", defaultValue: "Plan"),
                value: zone.planName ?? "—"
            )
            macMetaCell(
                label: String(localized: "ios.zone.meta.added", defaultValue: "Added"),
                value: zone.createdOn.map {
                    $0.formatted(.dateTime.month(.abbreviated).year())
                } ?? "—"
            )
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(FPColor.panel)
        .clipShape(RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous)
                .strokeBorder(FPColor.border, lineWidth: 1)
        )
    }

    @ViewBuilder
    private func macMetaCell(label: String, value: String, mono: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label.uppercased())
                .fpFont(size: 9, weight: .semibold, design: .monospaced)
                .tracking(0.9)
                .foregroundStyle(FPColor.textMutedDim)
            Text(value)
                .fpFont(size: 12.5, design: mono ? .monospaced : .default)
                .foregroundStyle(FPColor.text)
                .axLineLimit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    #endif

    @ViewBuilder
    private var iosHeroCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Top: globe icon + title + status + account · star in corner
            HStack(alignment: .top, spacing: 14) {
                #if os(iOS)
                IOSGlobeIcon(size: 52, color: zone.isActive ? FPColor.iOS.green : FPColor.iOS.mutedDim)
                #else
                ZStack {
                    Circle().fill(Color.accentColor.opacity(0.12)).frame(width: 56, height: 56)
                    Image(systemName: "globe")
                        .fpFont(size: 26, weight: .regular)
                        .foregroundStyle(FPColor.accentText)
                }
                #endif
                VStack(alignment: .leading, spacing: 6) {
                    Text(zone.name)
                        .fpFont(size: 24, weight: .heavy)
                        .tracking(-0.5)
                        .textSelection(.enabled)
                        .criticalText()
                    HStack(spacing: 8) {
                        #if os(iOS)
                        IOSPill(
                            color: zone.isActive ? FPColor.iOS.green : FPColor.iOS.mutedDim,
                            label: ZoneStatusLabel.localized(zone.status)
                        )
                        #else
                        StatusPill(
                            active: zone.isActive,
                            text: LocalizedStringResource(stringLiteral: ZoneStatusLabel.localized(zone.status))
                        )
                        #endif
                        if let accountName = zone.accountName {
                            Text(accountName)
                                .fpFont(size: 12)
                                .foregroundStyle(.secondary)
                                .axLineLimit()
                        }
                    }
                }
                Spacer(minLength: 0)
                FavoriteStarButton(zone: zone, size: 22)
                    .padding(.top, -10)
                    .padding(.trailing, -10)
            }
            .padding(20)

            // Meta grid 2×2
            #if os(iOS)
            Rectangle()
                .fill(FPColor.iOS.borderSoft)
                .frame(height: 1)
                .padding(.horizontal, 16)

            VStack(spacing: 18) {
                HStack(alignment: .top, spacing: 16) {
                    IOSMetaCell(
                        label: String(localized: "mac.zone.meta.zoneId", defaultValue: "Zone ID"),
                        value: String(zone.id.prefix(8)),
                        mono: true
                    )
                    IOSMetaCell(
                        label: String(localized: "mac.zone.meta.nameservers",
                                      defaultValue: "Name servers"),
                        value: zone.nameServersShort,
                        mono: true
                    )
                }
                HStack(alignment: .top, spacing: 16) {
                    IOSMetaCell(
                        label: String(localized: "mac.zone.meta.type", defaultValue: "Plan"),
                        value: zone.planName ?? "—"
                    )
                    IOSMetaCell(
                        label: String(localized: "ios.zone.meta.added", defaultValue: "Added"),
                        value: zone.createdOn.map {
                            $0.formatted(.dateTime.month(.abbreviated).year())
                        } ?? "—"
                    )
                }
            }
            .padding(20)
            #endif

            // Last purge timestamp
            if let lastPurgeAt {
                HStack(spacing: 6) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text(
                        String(
                            localized: "zoneDetail.lastPurge",
                            defaultValue: "Last purge: \(lastPurgeAt.formatted(date: .abbreviated, time: .shortened))"
                        )
                    )
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        #if os(iOS)
        .background(FPColor.iOS.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(FPColor.iOS.border, lineWidth: 1)
        )
        #else
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        #endif
    }

    @ViewBuilder
    private var actionsSection: some View {
        #if os(macOS)
        VStack(spacing: 10) {
            PurgeActionCard(
                variant: .primary,
                icon: "flame.fill",
                title: "zoneDetail.purgeEverything.cta",
                subtitle: "zoneDetail.purgeEverything.subtitle",
                ctaLabel: "mac.purge.cta.all",
                action: { showPurgeEverythingSheet = true },
                isRunning: purgeState == .running
            )
            .accessibilityLabel(
                Text(
                    String(
                        localized: "a11y.purgeButton",
                        defaultValue: "Purge all cache for \(zone.name). Destructive, cannot be undone."
                    )
                )
            )

            PurgeActionCard(
                variant: .neutral,
                icon: "list.bullet",
                title: "zoneDetail.purgeSelective.cta",
                subtitle: "zoneDetail.purgeSelective.subtitle",
                ctaLabel: "mac.purge.cta.selective",
                action: { showSelectivePurgeSheet = true }
            )

            ForEach(purgeModes) { mode in
                if let launcher = mode.launcher {
                    PurgeActionCard(
                        variant: .neutral,
                        icon: launcher.systemImage,
                        title: launcher.title,
                        subtitle: launcher.subtitle,
                        ctaLabel: launcher.actionLabel,
                        action: { openPurgeMode = OpenPurgeMode(id: mode.id) }
                    )
                }
            }
            ContributionList(purgeModes)
        }
        #else
        VStack(spacing: 12) {
            IOSPurgeGradientCTA(
                title: "zoneDetail.purgeEverything.cta",
                subtitle: "zoneDetail.purgeEverything.subtitle",
                action: { showPurgeEverythingSheet = true }
            )
            .accessibilityLabel(
                Text(
                    String(
                        localized: "a11y.purgeButton",
                        defaultValue: "Purge all cache for \(zone.name). Destructive, cannot be undone."
                    )
                )
            )

            IOSActionCard(
                icon: "list.bullet.rectangle",
                iconColor: FPColor.iOS.accentText,
                title: "zoneDetail.purgeSelective.cta",
                subtitle: "zoneDetail.purgeSelective.subtitle",
                action: { showSelectivePurgeSheet = true }
            )

            ForEach(purgeModes) { mode in
                if let launcher = mode.launcher {
                    IOSActionCard(
                        icon: launcher.systemImage,
                        iconColor: FPColor.iOS.accentText,
                        title: launcher.title,
                        subtitle: launcher.subtitle,
                        action: { openPurgeMode = OpenPurgeMode(id: mode.id) }
                    )
                }
            }
            ContributionList(purgeModes)
        }
        #endif
    }

    @ViewBuilder
    private var purgeResultCard: some View {
        switch purgeState {
        case .idle:
            EmptyView()
        case .running:
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("purge.running", bundle: .main)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        case .success(let id, _):
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .fpFont(size: 22)
                    .foregroundStyle(.white, FPColor.ok)
                VStack(alignment: .leading, spacing: 2) {
                    Text(purgeState.successDescription)
                        .font(.subheadline.weight(.semibold))
                    Text(id)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(FPColor.ok.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(FPColor.ok.opacity(0.3), lineWidth: 1)
            )
        case .failure(let message):
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .fpFont(size: 22)
                    .foregroundStyle(.white, FPColor.err)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                Spacer()
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(FPColor.err.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(FPColor.err.opacity(0.3), lineWidth: 1)
            )
        }
    }

    #if os(iOS)
    @ViewBuilder
    private var recentPurgesSection: some View {
        let events = appState.purgeHistory.events(forZone: zone.id, limit: 3)
        if !events.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                IOSOverline(text: String(localized: "ios.zone.recentPurges",
                                         defaultValue: "Recent purges"))
                    .padding(.horizontal, 4)

                VStack(spacing: 0) {
                    ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                        recentPurgeRow(event: event)
                        if index < events.count - 1 {
                            Rectangle()
                                .fill(FPColor.iOS.borderSoft)
                                .frame(height: 0.5)
                                .padding(.leading, 48)
                        }
                    }
                }
                .background(FPColor.iOS.card, in: RoundedRectangle(cornerRadius: 18))
                .overlay(
                    RoundedRectangle(cornerRadius: 18)
                        .strokeBorder(FPColor.iOS.border, lineWidth: 1)
                )
            }
        }
    }

    @ViewBuilder
    private func recentPurgeRow(event: PurgeHistoryStore.Event) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(FPColor.iOS.accent.opacity(0.15))
                    .frame(width: 28, height: 28)
                Image(systemName: eventSymbol(event))
                    .fpFont(size: 12, weight: .semibold)
                    .foregroundStyle(FPColor.iOS.accentText)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(eventTitle(event))
                    .fpFont(size: 14, weight: .semibold)
                    .foregroundStyle(.primary)
                Text(event.timestamp.formatted(.relative(presentation: .numeric)))
                    .fpFont(size: 11, design: .monospaced)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            switch event.outcome {
            case .ok:
                IOSPill(color: FPColor.iOS.green,
                        label: String(localized: "history.outcome.ok", defaultValue: "OK"))
            case .failed:
                IOSPill(color: FPColor.iOS.red,
                        label: String(localized: "history.outcome.failed", defaultValue: "Failed"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func eventSymbol(_ event: PurgeHistoryStore.Event) -> String {
        if case .described(_, let systemImage) = event.kind { return systemImage }
        return "flame.fill"
    }

    private func eventTitle(_ event: PurgeHistoryStore.Event) -> String {
        switch event.kind {
        case .everything:
            return String(localized: "ios.recent.everything", defaultValue: "Everything")
        case .urls(let n):
            return String(format: String(localized: "ios.recent.urls",
                                          defaultValue: "%lld URLs"), n)
        case .hosts(let n):
            return String(format: String(localized: "ios.recent.hosts",
                                          defaultValue: "%lld hosts"), n)
        case .described(let summary, _):
            return summary
        }
    }
    #endif

    private func performPurgeEverything() async {
        purgeState = .running
        Haptic.mediumImpact.play()
        do {
            let result = try await appState.cacheService.purgeEverything(zoneID: zone.id)
            purgeState = .success(result.id, kind: .everything)
            Haptic.success.play()
            Announcer.announce(String(localized: "purge.toast.single", defaultValue: "Purged \(zone.name)"))
        } catch CloudflareAPIError.cancelled {
            // Stopped while waiting out the rate limit: the user's choice, not an error.
            purgeState = .idle
            Announcer.announce(String(localized: "purge.stopped", defaultValue: "Stopped. Nothing was purged."))
        } catch {
            let msg = ErrorDisplay.userMessage(for: error, operation: "zoneDetail.purgeEverything")
            purgeState = .failure(msg)
            Haptic.error.play()
            Announcer.announce(String(localized: "purge.toast.singleFailed",
                                      defaultValue: "Couldn't purge \(zone.name): \(msg)"))
        }
    }

    private func apply(outcome: SelectivePurgeOutcome) {
        switch outcome {
        case .cancelled:
            break
        case .success(let purgeID, let count):
            purgeState = .success(purgeID, kind: .selective(count: count))
            Announcer.announce(purgeState.successDescription)
        case .failure(let message):
            purgeState = .failure(message)
            Announcer.announce(message)
        }
    }
}

/// The edition purge mode whose sheet is open.
private struct OpenPurgeMode: Identifiable, Equatable {
    let id: String
}

enum SelectivePurgeOutcome: Equatable {
    case cancelled
    case success(purgeID: String, count: Int)
    case failure(String)
}


private struct StatusPill: View {
    let active: Bool
    let text: LocalizedStringResource

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(active ? Color.green : Color.orange)
                .frame(width: 7, height: 7)
            Text(text)
                .font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(
            (active ? Color.green : Color.orange).opacity(0.14),
            in: Capsule()
        )
        .foregroundStyle(active ? Color.green : Color.orange)
    }
}

/// Helper: show nameservers as the short form "cara · nick" instead of the
/// full "cara.ns.cloudflare.com". Port of the iOS spec §3.2 preference.
extension Zone {
    var nameServersShort: String {
        guard let ns = nameServers, !ns.isEmpty else { return "—" }
        let labels = ns.compactMap { $0.split(separator: ".").first.map(String.init) }
        return labels.joined(separator: " · ")
    }
}
