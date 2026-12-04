import SwiftUI
import CloudflareKit
import EditionKit

/// Confirmation for a purge asked for by a `flarepurge://purge` link. A
/// link never purges by itself: this sheet names the zone, the account, the
/// URLs and where the link came from, and nothing is sent until the user
/// presses the destructive button (Cancel is the default, Esc cancels).
struct LinkPurgeSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Field?
    let request: LinkPurgeRequest

    @State private var phase: Phase = .confirm

    enum Phase: Equatable {
        case confirm
        case running
        case done(String)
        case failed(String)
    }

    private enum Field: Hashable { case cancel, confirm }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    scopeSection
                    resultSection
                    buttons
                }
                .padding(24)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .purgeWaitInset(.screen)
            .navigationTitle(Text("link.purge.title", bundle: .main))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
        .frame(minWidth: 380, minHeight: 360)
        .defaultFocus($focused, .cancel)
        .interactiveDismissDisabled(phase == .running)
        .countsAsPurgeSheet()
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(String(localized: "purgeConfirm.title", defaultValue: "Purge \(request.zone.name)?"))
                .fpFont(size: 22, weight: .semibold)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let label = appState.accounts.first(where: { $0.id == request.accountID })?.label {
                Text(String(format: String(localized: "link.purge.account", defaultValue: "Account: %@"), label))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Text(String(format: String(localized: "link.purge.from", defaultValue: "From: %@"), request.sourceLabel))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var scopeSection: some View {
        switch request.scope {
        case .everything:
            Text("purgeConfirm.body", bundle: .main)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        case .urls(let urls):
            VStack(alignment: .leading, spacing: 6) {
                Text("link.purge.urls.header", bundle: .main)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                ForEach(urls, id: \.self) { url in
                    Text(verbatim: url.absoluteString)
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                        .lineLimit(3)
                        .truncationMode(.middle)
                }
            }
        }
    }

    @ViewBuilder
    private var resultSection: some View {
        switch phase {
        case .confirm:
            EmptyView()
        case .running:
            HStack(spacing: 10) {
                ProgressView()
                Text("link.purge.running", bundle: .main)
            }
            .accessibilityElement(children: .combine)
        case .done(let message):
            Label {
                Text(message).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(FPColor.ok)
            }
        case .failed(let message):
            Label {
                Text(message).fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "xmark.octagon.fill").foregroundStyle(FPColor.err)
            }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        switch phase {
        case .confirm, .running:
            VStack(spacing: 10) {
                Button(role: .destructive) {
                    Task { await purge() }
                } label: {
                    Text(confirmLabel).frame(maxWidth: .infinity)
                }
                .buttonStyle(.fpBrand)
                .controlSize(.large)
                .keyboardShortcut(.delete, modifiers: .command)
                .focused($focused, equals: .confirm)
                .disabled(phase == .running)
                .accessibilityHint(Text("a11y.purgeConfirm.hint", bundle: .main))

                Button {
                    dismiss()
                } label: {
                    Text("action.cancel", bundle: .main).frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .keyboardShortcut(.cancelAction)
                .focused($focused, equals: .cancel)
                .disabled(phase == .running)
            }
        case .done, .failed:
            Button {
                dismiss()
            } label: {
                Text("action.done", bundle: .main).frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
    }

    private var confirmLabel: String {
        switch request.scope {
        case .everything:
            return String(localized: "zoneDetail.purgeEverything.cta", defaultValue: "Purge everything")
        case .urls(let urls) where urls.count == 1:
            return String(localized: "link.purge.url.cta", defaultValue: "Purge this URL")
        case .urls(let urls):
            return String(format: String(localized: "link.purge.urls.cta", defaultValue: "Purge %lld URLs"), urls.count)
        }
    }

    private func purge() async {
        phase = .running
        let service = appState.cacheService(forAccountID: request.accountID)
        let zone = request.zone
        do {
            switch request.scope {
            case .everything:
                _ = try await PurgeSourceContext.$label.withValue(request.sourceLabel) {
                    try await service.purgeEverything(zoneID: zone.id)
                }
                phase = .done(String(format: String(localized: "link.purge.done.everything",
                                                    defaultValue: "Purged everything in %@."), zone.name))
            case .urls(let urls):
                let batch = try await PurgeSourceContext.$label.withValue(request.sourceLabel) {
                    try await service.purgeURLs(zoneID: zone.id, urls: urls.map(\.absoluteString))
                }
                if batch.isFullSuccess {
                    phase = .done(urls.count == 1
                        ? String(format: String(localized: "link.purge.done.url",
                                                defaultValue: "Purged the URL from %@."), zone.name)
                        : String(format: String(localized: "link.purge.done.urls",
                                                defaultValue: "Purged %1$lld URLs of %2$@."), urls.count, zone.name))
                } else {
                    let failure = batch.chunks.first(where: { !$0.isSuccess })?.failure
                    phase = .failed(String(format: String(localized: "link.purge.failed",
                                                          defaultValue: "Couldn't purge: %@"),
                                           failure.map { ErrorDisplay.message(for: $0) } ?? ""))
                }
            }
            Announcer.announce(phaseMessage)
        } catch CloudflareAPIError.cancelled {
            phase = .failed(String(localized: "purge.stopped", defaultValue: "Stopped. Nothing was purged."))
        } catch {
            phase = .failed(String(format: String(localized: "link.purge.failed", defaultValue: "Couldn't purge: %@"),
                                   ErrorDisplay.userMessage(for: error, operation: "link.purge")))
            Announcer.announce(phaseMessage)
        }
    }

    private var phaseMessage: String {
        switch phase {
        case .done(let message), .failed(let message): return message
        default: return ""
        }
    }
}

/// A zone opened from a link, in a sheet with its own navigation.
struct LinkedZoneSheet: View {
    @Environment(\.dismiss) private var dismiss
    let zone: Zone

    var body: some View {
        NavigationStack {
            ZoneDetailView(zone: zone)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button {
                            dismiss()
                        } label: {
                            Text("action.done", bundle: .main)
                        }
                    }
                }
        }
        .frame(minWidth: 520, minHeight: 560)
    }
}
