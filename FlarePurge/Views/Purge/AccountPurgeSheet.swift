import SwiftUI
import CloudflareKit

/// One Cloudflare account's worth of zones, bundled as the input for
/// AccountPurgeSheet. Constructed from ZoneListViewModel.allZones
/// grouped by `Zone.accountID`.
struct AccountPurgeTarget: Identifiable, Hashable {
    let id: String
    let name: String
    let zones: [Zone]
}

extension AccountPurgeTarget {
    static let favoritesID = "__favorites__"

    /// "Purge all favorites", the same target from every entry point (Mac
    /// toolbar menu, iPhone flame menu, Mac compact button). Pass every
    /// favorite (`ZoneListViewModel.allFavorites`), not only the ones the
    /// search shows: the item says "all".
    static func allFavorites(_ zones: [Zone]) -> AccountPurgeTarget {
        AccountPurgeTarget(
            id: favoritesID,
            name: String(localized: "mac.bulk.favoritesTarget", defaultValue: "All favorites"),
            zones: zones
        )
    }
}

/// Modal sheet that confirms a "purge every zone in this Cloudflare
/// account" action and then drives a BulkPurgeCoordinator to execute
/// it. Reuses the same concurrency-capped coordinator as the favorites
/// bulk purge — same rate-limit safety, same per-zone outcome tracking.
struct AccountPurgeSheet: View {
    let target: AccountPurgeTarget
    let onClose: () -> Void

    @Environment(AppState.self) private var appState
    @State private var coordinator: BulkPurgeCoordinator?
    @State private var started = false
    @State private var runTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            Group {
                if let coordinator, started {
                    progressContent(coordinator: coordinator)
                } else {
                    confirmContent
                }
            }
            .navigationTitle(target.name)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if coordinator?.isRunning == true {
                        // Stops scheduling new zones; the ones in flight finish
                        // and are recorded (U-9).
                        Button(role: .destructive) {
                            runTask?.cancel()
                        } label: {
                            Text("bulk.stop", bundle: .main)
                        }
                    } else {
                        Button {
                            onClose()
                        } label: {
                            Text(started ? "action.done" : "action.cancel", bundle: .main)
                        }
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 520)
        #endif
        // A swipe used to close the sheet and leave the purge running with
        // no interface and no summary (U-9).
        .interactiveDismissDisabled(coordinator?.isRunning ?? false)
        .countsAsPurgeSheet()
    }

    // MARK: - Confirm

    @ViewBuilder
    private var confirmContent: some View {
        #if os(macOS)
        macConfirmContent
        #else
        iosConfirmContent
        #endif
    }

    #if os(macOS)
    // Mac — port of Mock2 layout: eyebrow + big title (account name in accent) +
    // targets preview grid + floating action bar at the bottom.
    private var macConfirmContent: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    // Header
                    VStack(alignment: .leading, spacing: 8) {
                        MonoTag(text: String(localized: "mac.accountPurge.eyebrow",
                                             defaultValue: "Account · Purge"))
                        Text(macHeading)
                        .fpFont(size: 28, weight: .semibold)
                        .tracking(-0.7)
                        .foregroundStyle(FPColor.text)
                        .fixedSize(horizontal: false, vertical: true)
                        Text(String(
                            localized: "accountPurge.confirmBody",
                            defaultValue: "Cloudflare will clear every cached response for every listed zone. The action cannot be undone."
                        ))
                        .fpFont(size: 13)
                        .foregroundStyle(FPColor.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    // Targets preview grid (2 columns of zone chips)
                    VStack(alignment: .leading, spacing: 12) {
                        MonoTag(text: String(localized: "mac.accountPurge.targets",
                                             defaultValue: "Targets"),
                                size: 10, color: FPColor.textMutedDim, prefix: nil)
                        LazyVGrid(
                            columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                            spacing: 8
                        ) {
                            ForEach(target.zones) { zone in
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(zone.isActive ? FPColor.ok : FPColor.warn)
                                        .frame(width: 5, height: 5)
                                    Text(zone.name)
                                        .fpFont(size: 11, design: .monospaced)
                                        .foregroundStyle(FPColor.text)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(FPColor.panelSoft, in: RoundedRectangle(cornerRadius: FPRadius.sm, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: FPRadius.sm, style: .continuous)
                                        .strokeBorder(FPColor.borderSoft, lineWidth: 1)
                                )
                            }
                        }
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
                .padding(.horizontal, 28)
                .padding(.top, 28)
                .padding(.bottom, 24)
            }
            .background(FPColor.bg)

            // Floating action bar (sticky bottom)
            HStack(spacing: 12) {
                Circle()
                    .fill(FPColor.accentText)
                    .frame(width: 7, height: 7)
                Text(String(
                    format: String(localized: "mac.accountPurge.selectedCount",
                                   defaultValue: "%lld zones selected"),
                    target.zones.count
                ))
                    .fpFont(size: 13, weight: .medium)
                    .foregroundStyle(FPColor.text)
                MonoTag(text: String(localized: "mac.accountPurge.apiCallRate",
                                     defaultValue: "· ~1 api call per zone"),
                        size: 10, color: FPColor.textMutedDim, prefix: nil)
                Spacer()
                Button { onClose() } label: {
                    Text("action.cancel", bundle: .main)
                        .fpFont(size: 12, weight: .medium)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                }
                .buttonStyle(.fpFocusRing)
                .overlay(
                    RoundedRectangle(cornerRadius: FPRadius.md, style: .continuous)
                        .strokeBorder(FPColor.border, lineWidth: 1)
                )
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("accountPurgeCancel")

                Button {
                    start()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "flame.fill")
                            .fpFont(size: 11, weight: .semibold)
                        Text(String(
                            format: String(
                                localized: "accountPurge.confirmCTA",
                                defaultValue: "Purge %lld zones"
                            ),
                            target.zones.count
                        ))
                    }
                    .fpFont(size: 13, weight: .semibold)
                    .foregroundStyle(FPColor.onAccent)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(FPColor.accent, in: RoundedRectangle(cornerRadius: FPRadius.md, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: FPRadius.md, style: .continuous)
                            .strokeBorder(.white.opacity(0.2), lineWidth: 1).blendMode(.overlay)
                    )
                    .shadow(color: FPColor.accent.opacity(0.22), radius: 8, x: 0, y: 4)
                }
                .buttonStyle(.fpFocusRing)
                // Never the default action (Return): the explicit ⌘⌫ (U-2).
                .keyboardShortcut(.delete, modifiers: .command)
                .help(Text("a11y.purgeConfirm.shortcutHelp", bundle: .main))
                .accessibilityIdentifier("accountPurgeConfirm")
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 14)
            .background(FPColor.bgChrome)
            .overlay(
                Rectangle().frame(height: 1).foregroundStyle(FPColor.border),
                alignment: .top
            )
        }
    }
    #endif

    @ViewBuilder
    private var iosConfirmContent: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(FPColor.warn.opacity(0.18))
                    .frame(width: 64, height: 64)
                    .blur(radius: 10)
                Circle()
                    .fill(FPColor.warn.opacity(0.18))
                    .frame(width: 56, height: 56)
                Image(systemName: "exclamationmark.triangle.fill")
                    .fpFont(size: 24, weight: .semibold)
                    .foregroundStyle(FPColor.warn)
            }
            .padding(.top, 18)

            VStack(spacing: 8) {
                Text(String(
                    format: String(
                        localized: "accountPurge.confirmTitle",
                        defaultValue: "Purge cache for %lld zones in %@?"
                    ),
                    target.zones.count, target.name
                ))
                .fpFont(size: 19, weight: .semibold)
                .tracking(-0.3)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

                Text(String(
                    localized: "accountPurge.confirmBody",
                    defaultValue: "Cloudflare will clear every cached response for every listed zone. The action cannot be undone."
                ))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            }

            List(target.zones) { zone in
                HStack(spacing: 10) {
                    Circle()
                        .fill(zone.isActive ? FPColor.ok : FPColor.warn)
                        .frame(width: 6, height: 6)
                    Text(zone.name)
                        .font(.footnote.monospaced())
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .listStyle(.plain)
            .frame(minHeight: 180, maxHeight: 260)

            Button(role: .destructive) {
                start()
            } label: {
                Text(String(
                    format: String(
                        localized: "accountPurge.confirmCTA",
                        defaultValue: "Purge %lld zones"
                    ),
                    target.zones.count
                ))
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.fpBrand)
            .controlSize(.large)
            .keyboardShortcut(.delete, modifiers: .command)
            .padding([.horizontal, .bottom])
        }
    }

    #if os(macOS)
    /// "Purge colorvivo — 9 zones." with the account name in the accent color.
    private var macHeading: AttributedString {
        let format = String(localized: "mac.accountPurge.heading",
                            defaultValue: "Purge %1$@ — %2$lld zones.")
        var text = AttributedString(String(format: format, target.name, target.zones.count))
        if let range = text.range(of: target.name) {
            text[range].foregroundColor = FPColor.accentText
        }
        return text
    }
    #endif

    // MARK: - Progress

    @ViewBuilder
    private func progressContent(coordinator: BulkPurgeCoordinator) -> some View {
        let total = coordinator.entries.count
        let done = coordinator.successCount + coordinator.failureCount
        VStack(spacing: 12) {
            ProgressView(value: Double(done), total: Double(max(total, 1)))
                .padding(.horizontal)
                .padding(.top, 12)

            // Cloudflare's rate limit (5 a minute per account on Free):
            // the zones wait and resume; stopping stops the whole run.
            PurgeWaitBanner(onCancel: { runTask?.cancel() })
                .padding(.horizontal)

            HStack(spacing: 14) {
                Label("\(coordinator.successCount)",
                      systemImage: "checkmark.circle.fill")
                    .foregroundStyle(FPColor.ok)
                Label("\(coordinator.failureCount)",
                      systemImage: "xmark.octagon.fill")
                    .foregroundStyle(FPColor.err)
                Label("\(coordinator.pendingCount)",
                      systemImage: "hourglass")
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .font(.footnote)
            .padding(.horizontal)
            // Numbers next to symbol names meant nothing to VoiceOver (A-5).
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(String(
                format: String(localized: "a11y.bulk.progress",
                               defaultValue: "%1$lld purged, %2$lld failed, %3$lld pending"),
                coordinator.successCount, coordinator.failureCount, coordinator.pendingCount
            )))

            List(coordinator.entries) { entry in
                HStack {
                    Image(systemName: icon(for: entry.state))
                        .foregroundStyle(tint(for: entry.state))
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.zone.name)
                            .font(.footnote.monospaced())
                            .criticalText()
                        if case .failed(let message) = entry.state {
                            // Whole message, under the name: it was a
                            // truncated line at the far right (U-8).
                            Text(message)
                                .font(.caption)
                                .foregroundStyle(FPColor.err)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
            #if os(macOS)
            .listStyle(.inset)
            #else
            .listStyle(.plain)
            #endif

            if !coordinator.isRunning {
                VStack(spacing: 10) {
                    let retryable = coordinator.failureCount + coordinator.pendingCount
                    if retryable > 0 {
                        Button {
                            retry(coordinator: coordinator)
                        } label: {
                            Text(String(format: String(localized: "bulk.retryFailed",
                                                       defaultValue: "Retry %lld not purged"),
                                        retryable))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    }
                    Button {
                        onClose()
                    } label: {
                        Text("action.done", bundle: .main)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.fpBrand)
                    .controlSize(.large)
                }
                .padding([.horizontal, .bottom])
            }
        }
    }

    // MARK: - Helpers

    private func start() {
        let c = BulkPurgeCoordinator(cacheService: appState.cacheService)
        c.prepare(zones: target.zones)
        coordinator = c
        started = true
        Haptic.warning.play()
        Announcer.announce(String(
            format: String(localized: "a11y.bulk.started", defaultValue: "Purging %lld zones…"),
            target.zones.count
        ))
        launch(c)
    }

    private func retry(coordinator c: BulkPurgeCoordinator) {
        c.prepareRetry()
        Haptic.warning.play()
        Announcer.announce(String(
            format: String(localized: "a11y.bulk.started", defaultValue: "Purging %lld zones…"),
            c.pendingCount
        ))
        launch(c)
    }

    private func launch(_ c: BulkPurgeCoordinator) {
        runTask = Task {
            await c.run()
            if c.failureCount == 0 && c.pendingCount == 0 {
                Haptic.success.play()
            } else {
                Haptic.error.play()
            }
            // Zones left pending by a stop count as not purged.
            Announcer.announce(PurgeFeedback.bulk(succeeded: c.successCount,
                                                  failed: c.failureCount + c.pendingCount).message)
        }
    }

    private func icon(for state: BulkPurgeCoordinator.ZoneState) -> String {
        switch state {
        case .pending: return "hourglass"
        case .inflight: return "arrow.2.circlepath"
        case .succeeded: return "checkmark.circle.fill"
        case .failed: return "xmark.octagon.fill"
        }
    }

    private func tint(for state: BulkPurgeCoordinator.ZoneState) -> Color {
        switch state {
        case .pending: return .secondary
        case .inflight: return FPColor.accentText
        case .succeeded: return FPColor.ok
        case .failed: return FPColor.err
        }
    }
}
