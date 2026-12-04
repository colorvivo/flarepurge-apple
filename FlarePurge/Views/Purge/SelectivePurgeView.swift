import SwiftUI
import CloudflareKit

struct SelectivePurgeView: View {
    @Environment(AppState.self) private var appState
    let zone: Zone
    let onFinished: (SelectivePurgeOutcome) -> Void

    @State private var model: SelectivePurgeDraft
    @State private var draft: String = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    /// `initialText`: entries to start with (a URL pasted in the zone
    /// search, R1), validated like anything typed.
    init(zone: Zone, initialText: String = "", onFinished: @escaping (SelectivePurgeOutcome) -> Void) {
        self.zone = zone
        self.onFinished = onFinished
        var draft = SelectivePurgeDraft(zoneName: zone.name)
        if !initialText.isEmpty { draft.add(initialText) }
        self._model = State(initialValue: draft)
    }

    private var target: SelectivePurgeTarget { model.target }
    private var entries: [String] { model.entries }

    var body: some View {
        #if os(macOS)
        macBody
        #else
        iosBody
        #endif
    }

    #if os(macOS)
    @ViewBuilder
    private var macBody: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Header
                    VStack(alignment: .leading, spacing: 8) {
                        MonoTag(text: String(localized: "mac.selective.eyebrow",
                                             defaultValue: "Selective Purge"))
                        Text(zone.name)
                            .fpFont(size: 26, weight: .semibold)
                            .tracking(-0.55)
                            .foregroundStyle(FPColor.text)
                            .textSelection(.enabled)
                        Text(String(localized: "mac.selective.subtitle",
                                    defaultValue: "Invalidate specific URLs or hostnames without wiping the whole zone."))
                            .fpFont(size: 13)
                            .foregroundStyle(FPColor.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    // Segmented picker — custom Mac style
                    segmentedPicker

                    // Input form card
                    inputCard

                    // Entries list
                    if !entries.isEmpty {
                        entriesSection
                    }

                    // Error callout
                    if let errorMessage {
                        errorCallout(errorMessage)
                    }

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 28)
                .padding(.top, 28)
                .padding(.bottom, 24)
            }
            .background(FPColor.bg)

            // Cloudflare's rate limit: countdown, resumes on its own.
            PurgeWaitBanner()
                .padding(.horizontal, 28)
                .padding(.vertical, 8)

            // Floating action bar
            macActionBar
        }
        .frame(minWidth: 560, minHeight: 520)
    }

    private var segmentedPicker: some View {
        HStack(spacing: 0) {
            segmentButton(
                title: String(localized: "selective.tagUrls", defaultValue: "URLs"),
                icon: "link",
                isActive: target == .urls
            ) {
                // Each type keeps its own list (U-7).
                model.target = .urls
                errorMessage = nil
            }
            segmentButton(
                title: String(localized: "selective.tagHosts", defaultValue: "Hostnames"),
                icon: "globe",
                isActive: target == .hosts
            ) {
                // Each type keeps its own list (U-7).
                model.target = .hosts
                errorMessage = nil
            }
        }
        .padding(4)
        .background(FPColor.panelSoft, in: RoundedRectangle(cornerRadius: FPRadius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: FPRadius.md, style: .continuous)
                .strokeBorder(FPColor.border, lineWidth: 1)
        )
    }

    @ViewBuilder
    private func segmentButton(title: String, icon: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .fpFont(size: 12, weight: .medium)
                Text(title)
                    .fpFont(size: 13, weight: isActive ? .semibold : .regular)
            }
            .foregroundStyle(isActive ? FPColor.text : FPColor.textMuted)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(
                isActive ? FPColor.panel : Color.clear,
                in: RoundedRectangle(cornerRadius: FPRadius.sm, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: FPRadius.sm, style: .continuous)
                    .strokeBorder(isActive ? FPColor.accent.opacity(0.35) : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.fpFocusRing)
        .accessibilityAddTraits(isActive ? [.isSelected] : [])
    }

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                MonoTag(text: addFieldLabel, size: 10, color: FPColor.textMutedDim, prefix: nil)
                Spacer()
                Text(String(localized: "mac.selective.hint",
                            defaultValue: "Enter one per line · press ⌘⏎ to add"))
                    .fpFont(size: 10.5, design: .monospaced)
                    .foregroundStyle(FPColor.textMuted)
            }

            // Input field — explicit placeholder in muted color, no zone.name pre-baked
            HStack(alignment: .center, spacing: 10) {
                TextField(text: $draft, prompt: Text(placeholder), axis: .vertical) {
                    Text(addFieldLabel)
                }
                    .textFieldStyle(.plain)
                    .fpFont(size: 13, design: .monospaced)
                    .foregroundStyle(FPColor.text)
                    .lineLimit(1...5)
                    .onSubmit {
                        addDraft()
                    }

                Button {
                    addDraft()
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .fpFont(size: 18)
                        .foregroundStyle(canAdd ? FPColor.accentText : FPColor.textMutedDim)
                }
                .buttonStyle(.fpFocusRing)
                .disabled(!canAdd)
                .keyboardShortcut(.return, modifiers: .command)
                .accessibilityLabel(Text(target == .urls ? "selective.addUrl" : "selective.addHost", bundle: .main))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(FPColor.panelSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(FPColor.border, lineWidth: 1)
            )

            Text(target == .urls ? "selective.footerUrls" : "selective.footerHosts", bundle: .main)
                .fpFont(size: 11.5)
                .foregroundStyle(FPColor.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(FPColor.panel, in: RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous)
                .strokeBorder(FPColor.border, lineWidth: 1)
        )
    }

    private var entriesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                MonoTag(text: String(localized: "mac.selective.queued",
                                     defaultValue: "Queued"),
                        size: 10, color: FPColor.textMutedDim, prefix: nil)
                Text("\(entries.count)")
                    .fpFont(size: 10, weight: .semibold, design: .monospaced)
                    .foregroundStyle(FPColor.accentText)
                Spacer()
                Button {
                    model.removeAll()
                } label: {
                    Text(String(localized: "mac.selective.clearAll", defaultValue: "Clear all"))
                        .fpFont(size: 11, weight: .medium)
                        .foregroundStyle(FPColor.textMuted)
                }
                .buttonStyle(.fpFocusRing)
            }

            VStack(spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.element) { index, entry in
                    HStack(spacing: 10) {
                        Image(systemName: target == .urls ? "link" : "globe")
                            .fpFont(size: 11)
                            .foregroundStyle(FPColor.accentText)
                            .frame(width: 16)
                            .accessibilityHidden(true)
                        Text(entry)
                            .fpFont(size: 12, design: .monospaced)
                            .foregroundStyle(FPColor.text)
                            .criticalText()
                            .textSelection(.enabled)
                        Spacer()
                        Button {
                            model.remove(entry)
                        } label: {
                            Image(systemName: "xmark")
                                .fpFont(size: 10, weight: .semibold)
                                .foregroundStyle(FPColor.textMuted)
                                .frame(width: 20, height: 20)
                                .background(FPColor.panelSoft, in: Circle())
                        }
                        .buttonStyle(.fpFocusRing)
                        .accessibilityLabel(Text(String(localized: "a11y.removeEntry",
                                                        defaultValue: "Remove entry")))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .overlay(alignment: .top) {
                        if index > 0 {
                            Rectangle().fill(FPColor.borderSoft).frame(height: 1)
                        }
                    }
                }
            }
            .background(FPColor.panel)
            .clipShape(RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: FPRadius.lg, style: .continuous)
                    .strokeBorder(FPColor.border, lineWidth: 1)
            )
        }
    }

    @ViewBuilder
    private func errorCallout(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .fpFont(size: 13)
                .foregroundStyle(FPColor.err)
                .padding(.top, 1)
            Text(message)
                .fpFont(size: 12)
                .foregroundStyle(FPColor.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(FPColor.err.opacity(0.08), in: RoundedRectangle(cornerRadius: FPRadius.md, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: FPRadius.md, style: .continuous)
                .strokeBorder(FPColor.err.opacity(0.3), lineWidth: 1)
        )
    }

    private var macActionBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Circle()
                    .fill(entries.isEmpty ? FPColor.textMutedDim : FPColor.accentText)
                    .frame(width: 7, height: 7)
                Text(String(
                    format: String(localized: "selective.countToPurge",
                                   defaultValue: "%d to purge"),
                    entries.count
                ))
                .fpFont(size: 13, weight: .medium)
                .foregroundStyle(FPColor.text)
            }
            Spacer()
            Button { onFinished(.cancelled) } label: {
                Text("action.cancel", bundle: .main)
                    .fpFont(size: 12, weight: .medium)
                    .foregroundStyle(FPColor.text)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .overlay(
                        RoundedRectangle(cornerRadius: FPRadius.md, style: .continuous)
                            .strokeBorder(FPColor.border, lineWidth: 1)
                    )
            }
            .buttonStyle(.fpFocusRing)
            .keyboardShortcut(.cancelAction)

            Button {
                Task { await submit() }
            } label: {
                HStack(spacing: 6) {
                    if isSubmitting {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(FPColor.onAccent)
                    } else {
                        Image(systemName: "flame.fill")
                            .fpFont(size: 11, weight: .semibold)
                    }
                    Text("zoneDetail.purgeSelective.cta", bundle: .main)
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
                .opacity((entries.isEmpty || isSubmitting) ? 0.5 : 1)
            }
            .buttonStyle(.fpFocusRing)
            .disabled(entries.isEmpty || isSubmitting)
            // Not the default action (Return adds lines in the field): an
            // explicit ⇧⌘⏎, since ⌘⌫ would clash with text editing (U-2).
            .keyboardShortcut(.return, modifiers: [.command, .shift])
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 14)
        .background(FPColor.bgChrome)
        .overlay(
            Rectangle().frame(height: 1).foregroundStyle(FPColor.border),
            alignment: .top
        )
    }

    private var addFieldLabel: String {
        target == .urls
            ? String(localized: "selective.addUrl", defaultValue: "Add URL")
            : String(localized: "selective.addHost", defaultValue: "Add hostname")
    }

    private var canAdd: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    #endif

    @ViewBuilder
    private var iosBody: some View {
        #if os(iOS)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Zone header card
                    zoneHeaderCardIOS
                        .padding(.horizontal, 16)

                    // Segmented picker: URLs / hostnames.
                    segmentedPickerIOS
                        .padding(.horizontal, 16)

                    Text(String(
                        localized: "ios.selective.hint",
                        defaultValue: "Paste up to 100 URLs. We batch automatically if more."
                    ))
                    .fpFont(size: 13)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)
                    .fixedSize(horizontal: false, vertical: true)

                    // Numbered entries + new input row
                    numberedEntriesList
                        .padding(.horizontal, 16)

                    // Counter
                    HStack(spacing: 6) {
                        Text("\(entries.count)")
                            .fpFont(size: 13, weight: .semibold, design: .monospaced)
                            .foregroundStyle(FPColor.iOS.accentText)
                        Text(target == .urls
                            ? String(localized: "selective.tagUrls", defaultValue: "URLs")
                            : String(localized: "selective.tagHosts", defaultValue: "Hosts"))
                            .fpFont(size: 13, design: .monospaced)
                            .foregroundStyle(.secondary)
                        Text("·").foregroundStyle(.tertiary)
                        Text(String(
                            format: String(
                                localized: "ios.selective.remaining",
                                defaultValue: "%lld remaining in this batch"
                            ),
                            SelectivePurgeDraft.remainingInBatch(count: entries.count)
                        ))
                        .fpFont(size: 13, design: .monospaced)
                        .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 20)

                    if let errorMessage {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(FPColor.iOS.red)
                            Text(errorMessage)
                                .fpFont(size: 13)
                                .foregroundStyle(.primary)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(FPColor.iOS.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(FPColor.iOS.red.opacity(0.3), lineWidth: 1)
                        )
                        .padding(.horizontal, 16)
                    }

                    PurgeWaitBanner()
                        .padding(.horizontal, 16)

                    Color.clear.frame(height: 24)
                }
                .padding(.top, 12)
            }
            .navigationTitle(Text("zoneDetail.purgeSelective.cta", bundle: .main))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        onFinished(.cancelled)
                    } label: {
                        Text("action.cancel", bundle: .main)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if isSubmitting {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(String(
                                format: String(
                                    localized: "ios.selective.purgeCount",
                                    defaultValue: "Purge %lld"
                                ),
                                entries.count
                            ))
                            .fontWeight(.bold)
                        }
                    }
                    .disabled(entries.isEmpty || isSubmitting)
                }
            }
        }
        #else
        EmptyView()
        #endif
    }

    #if os(iOS)
    @ViewBuilder
    private var zoneHeaderCardIOS: some View {
        HStack(spacing: 12) {
            IOSGlobeIcon(size: 42, color: zone.isActive ? FPColor.iOS.green : FPColor.iOS.mutedDim)
            VStack(alignment: .leading, spacing: 3) {
                Text(zone.name)
                    .fpFont(size: 17, weight: .bold)
                    .foregroundStyle(.primary)
                    .criticalText()
                if let accountName = zone.accountName {
                    Text(accountName)
                        .fpFont(size: 12)
                        .foregroundStyle(.secondary)
                        .axLineLimit()
                        .truncationMode(.middle)
                }
            }
            Spacer()
            IOSPill(
                color: zone.isActive ? FPColor.iOS.green : FPColor.iOS.mutedDim,
                label: ZoneStatusLabel.localized(zone.status)
            )
        }
        .padding(14)
        .background(FPColor.iOS.card, in: RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(FPColor.iOS.border, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var segmentedPickerIOS: some View {
        HStack(spacing: 0) {
            segmentIOS(title: String(localized: "selective.tagUrls", defaultValue: "URLs"),
                       isActive: target == .urls) { model.target = .urls; errorMessage = nil }
            segmentIOS(title: String(localized: "selective.tagHosts", defaultValue: "Hostnames"),
                       isActive: target == .hosts) { model.target = .hosts; errorMessage = nil }
        }
        .padding(4)
        .background(FPColor.iOS.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(FPColor.iOS.border, lineWidth: 1)
        )
    }

    @ViewBuilder
    private func segmentIOS(title: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .fpFont(size: 15, weight: isActive ? .bold : .medium)
                .foregroundStyle(isActive ? AnyShapeStyle(FPColor.iOS.text) : AnyShapeStyle(FPColor.iOS.muted))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(
                    isActive ? AnyShapeStyle(FPColor.iOS.cardSoft) : AnyShapeStyle(Color.clear),
                    in: RoundedRectangle(cornerRadius: 10)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(isActive ? FPColor.iOS.border : Color.clear, lineWidth: 1)
                )
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.fpFocusRing)
        .accessibilityAddTraits(isActive ? [.isSelected] : [])
    }

    @ViewBuilder
    private var numberedEntriesList: some View {
        VStack(spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.element) { index, entry in
                HStack(spacing: 10) {
                    Text(String(format: "%02d", index + 1))
                        .fpFont(size: 12, weight: .medium, design: .monospaced)
                        .foregroundStyle(FPColor.iOS.mutedDim)
                        .frame(width: 22, alignment: .trailing)
                    Text(entry)
                        .fpFont(size: 13, design: .monospaced)
                        .foregroundStyle(.primary)
                        .criticalText()
                        .textSelection(.enabled)
                    Spacer(minLength: 6)
                    Button {
                        model.remove(entry)
                        Haptic.lightSelection.play()
                    } label: {
                        Image(systemName: "xmark")
                            .fpFont(size: 11, weight: .bold)
                            .foregroundStyle(FPColor.iOS.muted)
                            .frame(width: 24, height: 24)
                            .background(FPColor.iOS.cardSoft, in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.fpFocusRing)
                    .accessibilityLabel(Text(String(localized: "a11y.removeEntry",
                                                    defaultValue: "Remove entry")))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(FPColor.iOS.borderSoft)
                        .frame(height: 0.5)
                        .padding(.leading, 46)
                }
            }

            // New input row with pulsing + button
            HStack(spacing: 10) {
                Text(String(format: "%02d", entries.count + 1))
                    .fpFont(size: 12, weight: .medium, design: .monospaced)
                    .foregroundStyle(FPColor.iOS.mutedDim)
                    .frame(width: 22, alignment: .trailing)
                // Vertical axis: a multi-line paste keeps its line breaks
                // (a one-line field turned them into spaces), U-6.
                TextField(text: $draft, prompt: Text(placeholder), axis: .vertical) {
                    Text(target == .urls ? "selective.addUrl" : "selective.addHost", bundle: .main)
                }
                    .lineLimit(1...6)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .fpFont(size: 13, design: .monospaced)
                    .foregroundStyle(.primary)
                    .onSubmit { addDraft() }
                Button {
                    addDraft()
                } label: {
                    Image(systemName: "plus")
                        .fpFont(size: 13, weight: .bold)
                        .foregroundStyle(canAddIOS ? FPColor.onAccent : FPColor.iOS.card)
                        .frame(width: 24, height: 24)
                        .background(
                            canAddIOS ? FPColor.iOS.accent : FPColor.iOS.mutedDim,
                            in: Circle()
                        )
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.fpFocusRing)
                .disabled(!canAddIOS)
                .accessibilityLabel(Text(target == .urls ? "selective.addUrl" : "selective.addHost", bundle: .main))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .background(FPColor.iOS.card, in: RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(FPColor.iOS.border, lineWidth: 1)
        )
    }

    private var canAddIOS: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    #endif

    private var placeholder: String {
        target == .urls
            ? "https://\(zone.name)/style.css"
            : "sub.\(zone.name)"
    }

    /// Adds what was typed or pasted: one entry per line, space or comma.
    /// Entries outside the zone are not added and are named in the error
    /// callout, before anything is sent (U-6).
    private func addDraft() {
        let rejected = model.add(draft)
        if rejected.isEmpty {
            draft = ""
            errorMessage = nil
        } else {
            // Leave only the rejected entries in the field so they can be fixed.
            draft = rejected.map(\.entry).joined(separator: "\n")
            errorMessage = String(
                format: String(localized: "selective.rejected",
                               defaultValue: "Not added, they don't belong to %1$@: %2$@"),
                zone.name, rejected.map(\.entry).joined(separator: ", ")
            )
            // Say where a URL from another zone belongs (R1), matched on the
            // loaded zone names; nothing is sent.
            let zones = appState.activeZoneList?.allZones ?? []
            if let other = rejected.lazy.compactMap({ rejection -> (String, Zone)? in
                guard case .notInZone(let entry) = rejection,
                      let match = ZoneLookup.zone(for: entry, in: zones), match.id != zone.id else { return nil }
                return (entry, match)
            }).first {
                errorMessage = (errorMessage ?? "") + " " + String(
                    format: String(localized: "selective.otherZone",
                                   defaultValue: "%1$@ belongs to the zone %2$@: purge it from there."),
                    other.0, other.1.name
                )
            }
            Haptic.warning.play()
            Announcer.announce(errorMessage ?? "")
        }
    }

    private func submit() async {
        errorMessage = nil
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            switch target {
            case .urls:
                let sent = entries
                let batch = try await appState.cacheService.purgeURLs(zoneID: zone.id, urls: sent)
                if batch.isFullSuccess {
                    Haptic.success.play()
                    onFinished(.success(purgeID: batch.firstPurgeID ?? "", count: sent.count))
                } else if batch.chunks.contains(where: { $0.failure == .cancelled }) {
                    // The user stopped the wait on the rate limit: keep what
                    // wasn't sent, so purging again sends exactly that.
                    model.keepOnlyFailures(of: batch, sent: sent)
                    errorMessage = String(
                        format: String(localized: "selective.stoppedRetry",
                                       defaultValue: "Stopped. %lld URLs were not purged and are still in the list: purge again to send them."),
                        entries.count
                    )
                    Announcer.announce(errorMessage ?? "")
                } else if batch.successCount > 0 {
                    // Keep only what failed, so the purge button retries it (U-8).
                    model.keepOnlyFailures(of: batch, sent: sent)
                    errorMessage = String(
                        format: String(
                            localized: "selective.partialFailure",
                            defaultValue: "%1$lld of %2$lld batches purged; %3$lld failed."
                        ),
                        batch.successCount, batch.chunks.count, batch.failureCount
                    ) + " " + String(
                        format: String(localized: "selective.retryHint",
                                       defaultValue: "Only the %lld URLs that failed are left: purge again to retry."),
                        entries.count
                    )
                    if let failure = batch.firstFailure {
                        ErrorDisplay.log(failure, operation: "purge.selective.submit.partial")
                    }
                    Haptic.warning.play()
                    Announcer.announce(errorMessage ?? "")
                } else if let failure = batch.firstFailure {
                    errorMessage = ErrorDisplay.userMessage(for: failure, operation: "purge.selective.submit")
                    Haptic.error.play()
                    Announcer.announce(errorMessage ?? "")
                }
            case .hosts:
                let result = try await appState.cacheService.purgeHosts(zoneID: zone.id, hosts: entries)
                Haptic.success.play()
                onFinished(.success(purgeID: result.id, count: entries.count))
            }
        } catch {
            errorMessage = ErrorDisplay.userMessage(for: error, operation: "purge.selective.submit")
            Haptic.error.play()
            Announcer.announce(errorMessage ?? "")
        }
    }
}
