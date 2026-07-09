import SwiftUI
import CloudflareKit

struct SelectivePurgeView: View {
    @Environment(AppState.self) private var appState
    let zone: Zone
    let onFinished: (SelectivePurgeOutcome) -> Void

    @State private var target: SelectivePurgeViewModel.Target = .urls
    @State private var entries: [String] = []
    @State private var draft: String = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?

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
                            .font(.scaled(size: 26, weight: .semibold))
                            .tracking(-0.55)
                            .foregroundStyle(FPColor.text)
                            .textSelection(.enabled)
                        Text(String(localized: "mac.selective.subtitle",
                                    defaultValue: "Invalidate specific URLs or hostnames without wiping the whole zone."))
                            .font(.scaled(size: 13))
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
                target = .urls
                entries.removeAll()
                draft = ""
                errorMessage = nil
            }
            segmentButton(
                title: String(localized: "selective.tagHosts", defaultValue: "Hostnames"),
                icon: "globe",
                isActive: target == .hosts
            ) {
                target = .hosts
                entries.removeAll()
                draft = ""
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
                    .font(.scaled(size: 12, weight: .medium))
                Text(title)
                    .font(.scaled(size: 13, weight: isActive ? .semibold : .regular))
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
        .buttonStyle(.plain)
    }

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                MonoTag(text: addFieldLabel, size: 10, color: FPColor.textMutedDim, prefix: nil)
                Spacer()
                Text(String(localized: "mac.selective.hint",
                            defaultValue: "Enter one per line · press ⌘⏎ to add"))
                    .font(.scaled(size: 10.5, design: .monospaced))
                    .foregroundStyle(FPColor.textMuted)
            }

            // Input field — explicit placeholder in muted color, no zone.name pre-baked
            HStack(alignment: .center, spacing: 10) {
                TextField("", text: $draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.scaled(size: 13, design: .monospaced))
                    .foregroundStyle(FPColor.text)
                    .lineLimit(1...5)
                    .onSubmit {
                        addDraft()
                    }
                    .overlay(alignment: .leading) {
                        if draft.isEmpty {
                            Text(placeholder)
                                .font(.scaled(size: 13, design: .monospaced))
                                .foregroundStyle(FPColor.textMutedDim)
                                .allowsHitTesting(false)
                        }
                    }

                Button {
                    addDraft()
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.scaled(size: 18))
                        .foregroundStyle(canAdd ? FPColor.accent : FPColor.textMutedDim)
                }
                .buttonStyle(.plain)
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
                .font(.scaled(size: 11.5))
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
                    .font(.scaled(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(FPColor.accent)
                Spacer()
                Button {
                    entries.removeAll()
                } label: {
                    Text(String(localized: "mac.selective.clearAll", defaultValue: "Clear all"))
                        .font(.scaled(size: 11, weight: .medium))
                        .foregroundStyle(FPColor.textMuted)
                }
                .buttonStyle(.plain)
            }

            VStack(spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                    HStack(spacing: 10) {
                        Image(systemName: target == .urls ? "link" : "globe")
                            .font(.scaled(size: 11))
                            .foregroundStyle(FPColor.accent)
                            .frame(width: 16)
                        Text(entry)
                            .font(.scaled(size: 12, design: .monospaced))
                            .foregroundStyle(FPColor.text)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                        Spacer()
                        Button {
                            entries.remove(at: index)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.scaled(size: 10, weight: .semibold))
                                .foregroundStyle(FPColor.textMuted)
                                .frame(width: 20, height: 20)
                                .background(FPColor.panelSoft, in: Circle())
                        }
                        .buttonStyle(.plain)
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
                .font(.scaled(size: 13))
                .foregroundStyle(FPColor.err)
                .padding(.top, 1)
            Text(message)
                .font(.scaled(size: 12))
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
                    .fill(entries.isEmpty ? FPColor.textMutedDim : FPColor.accent)
                    .frame(width: 7, height: 7)
                Text(String(
                    format: String(localized: "selective.countToPurge",
                                   defaultValue: "%d to purge"),
                    entries.count
                ))
                .font(.scaled(size: 13, weight: .medium))
                .foregroundStyle(FPColor.text)
            }
            Spacer()
            Button { onFinished(.cancelled) } label: {
                Text("action.cancel", bundle: .main)
                    .font(.scaled(size: 12, weight: .medium))
                    .foregroundStyle(FPColor.text)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .overlay(
                        RoundedRectangle(cornerRadius: FPRadius.md, style: .continuous)
                            .strokeBorder(FPColor.border, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)

            Button {
                Task { await submit() }
            } label: {
                HStack(spacing: 6) {
                    if isSubmitting {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(Color(red: 0x12/255, green: 0x0A/255, blue: 0))
                    } else {
                        Image(systemName: "flame.fill")
                            .font(.scaled(size: 11, weight: .semibold))
                    }
                    Text("zoneDetail.purgeSelective.cta", bundle: .main)
                }
                .font(.scaled(size: 13, weight: .semibold))
                .foregroundStyle(Color(red: 0x12/255, green: 0x0A/255, blue: 0))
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
            .buttonStyle(.plain)
            .disabled(entries.isEmpty || isSubmitting)
            .keyboardShortcut(.defaultAction)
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

                    // Segmented picker (URLs / Hosts only — Tags/Prefix are Enterprise)
                    segmentedPickerIOS
                        .padding(.horizontal, 16)

                    Text(String(
                        localized: "ios.selective.hint",
                        defaultValue: "Paste up to 30 URLs. We batch automatically if more."
                    ))
                    .font(.scaled(size: 13))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 20)
                    .fixedSize(horizontal: false, vertical: true)

                    // Numbered entries + new input row
                    numberedEntriesList
                        .padding(.horizontal, 16)

                    // Counter
                    HStack(spacing: 6) {
                        Text("\(entries.count)")
                            .font(.scaled(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(FPColor.iOS.accent)
                        Text(target == .urls
                            ? String(localized: "selective.tagUrls", defaultValue: "URLs")
                            : String(localized: "selective.tagHosts", defaultValue: "Hosts"))
                            .font(.scaled(size: 13, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Text("·").foregroundStyle(.tertiary)
                        Text(String(
                            format: String(
                                localized: "ios.selective.remaining",
                                defaultValue: "%lld remaining in this batch"
                            ),
                            max(0, 30 - entries.count)
                        ))
                        .font(.scaled(size: 13, design: .monospaced))
                        .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 20)

                    if let errorMessage {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(FPColor.iOS.red)
                            Text(errorMessage)
                                .font(.scaled(size: 13))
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
                    .font(.scaled(size: 17, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let accountName = zone.accountName {
                    Text(accountName)
                        .font(.scaled(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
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
            segmentIOS(title: "URLs", isActive: target == .urls) { target = .urls }
            segmentIOS(title: "Hosts", isActive: target == .hosts) { target = .hosts }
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
                .font(.scaled(size: 15, weight: isActive ? .bold : .medium))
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
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var numberedEntriesList: some View {
        VStack(spacing: 0) {
            ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                HStack(spacing: 10) {
                    Text(String(format: "%02d", index + 1))
                        .font(.scaled(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(FPColor.iOS.mutedDim)
                        .frame(width: 22, alignment: .trailing)
                    Text(entry)
                        .font(.scaled(size: 13, design: .monospaced))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Spacer(minLength: 6)
                    Button {
                        entries.remove(at: index)
                        Haptic.lightSelection.play()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.scaled(size: 11, weight: .bold))
                            .foregroundStyle(FPColor.iOS.muted)
                            .frame(width: 24, height: 24)
                            .background(FPColor.iOS.cardSoft, in: Circle())
                    }
                    .buttonStyle(.plain)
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
                    .font(.scaled(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(FPColor.iOS.mutedDim)
                    .frame(width: 22, alignment: .trailing)
                TextField("", text: $draft)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .font(.scaled(size: 13, design: .monospaced))
                    .foregroundStyle(.primary)
                    .overlay(alignment: .leading) {
                        if draft.isEmpty {
                            Text(placeholder)
                                .font(.scaled(size: 13, design: .monospaced))
                                .foregroundStyle(FPColor.iOS.mutedDim)
                                .allowsHitTesting(false)
                        }
                    }
                    .onSubmit { addDraft() }
                Button {
                    addDraft()
                } label: {
                    Image(systemName: "plus")
                        .font(.scaled(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(
                            canAddIOS ? FPColor.iOS.accent : FPColor.iOS.mutedDim,
                            in: Circle()
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canAddIOS)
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

    private func addDraft() {
        // The hint invites pasting one entry per line ("Paste up to 30 URLs. We
        // batch automatically if more."). Split on newlines so a multi-line
        // paste becomes many entries instead of one malformed entry with
        // embedded newlines (which the API would reject). purgeURLs chunks at
        // 30 server-side, so more than 30 is fine.
        let parts = draft
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !parts.isEmpty else { return }
        // Append in order, skipping duplicates already in the list.
        for part in parts where !entries.contains(part) {
            entries.append(part)
        }
        draft = ""
    }

    private func submit() async {
        errorMessage = nil
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            switch target {
            case .urls:
                let batch = try await appState.cacheService.purgeURLs(zoneID: zone.id, urls: entries)
                if batch.isFullSuccess {
                    Haptic.success.play()
                    onFinished(.success(purgeID: batch.firstPurgeID ?? "", count: entries.count))
                } else if batch.successCount > 0 {
                    errorMessage = String(
                        format: String(
                            localized: "selective.partialFailure",
                            defaultValue: "%d of %d batches purged; %d failed. Retry the failures."
                        ),
                        batch.successCount, batch.chunks.count, batch.failureCount
                    )
                    if let failure = batch.firstFailure {
                        ErrorDisplay.log(failure, operation: "purge.selective.submit.partial")
                    }
                    Haptic.warning.play()
                } else if let failure = batch.firstFailure {
                    errorMessage = ErrorDisplay.userMessage(for: failure, operation: "purge.selective.submit")
                    Haptic.error.play()
                }
            case .hosts:
                let result = try await appState.cacheService.purgeHosts(zoneID: zone.id, hosts: entries)
                Haptic.success.play()
                onFinished(.success(purgeID: result.id, count: entries.count))
            }
        } catch {
            errorMessage = ErrorDisplay.userMessage(for: error, operation: "purge.selective.submit")
            Haptic.error.play()
        }
    }
}
