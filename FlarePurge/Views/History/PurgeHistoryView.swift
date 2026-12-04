import SwiftUI
import CloudflareKit

/// Every purge made on this device, newest first and grouped by day
/// (UX audit 2026-12, U-4). Shown as a tab on iPhone, a sidebar section on
/// iPad and Mac, and its own window on Mac (⌘Y).
struct PurgeHistoryView: View {
    @Environment(AppState.self) private var appState
    @State private var confirmClear = false

    var body: some View {
        let events = appState.purgeHistory.events
        Group {
            if events.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text("history.empty.title", bundle: .main)
                    } icon: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                } description: {
                    Text("history.empty.message", bundle: .main)
                }
            } else {
                List {
                    ForEach(Self.days(of: events), id: \.day) { group in
                        Section {
                            ForEach(group.events) { event in
                                PurgeHistoryRow(event: event)
                            }
                        } header: {
                            Text(group.day, format: .dateTime.weekday(.wide).day().month(.wide))
                                .accessibilityAddTraits(.isHeader)
                        }
                    }
                }
            }
        }
        .navigationTitle(Text("history.title", bundle: .main))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(role: .destructive) {
                    confirmClear = true
                } label: {
                    Label {
                        Text("history.clear", bundle: .main)
                    } icon: {
                        Image(systemName: "trash")
                    }
                }
                .disabled(events.isEmpty)
                .help(Text("history.clear", bundle: .main))
            }
        }
        .confirmationDialog(
            Text("history.clear.confirm.title", bundle: .main),
            isPresented: $confirmClear,
            titleVisibility: .visible
        ) {
            Button(role: .destructive) {
                appState.purgeHistory.clear()
                Announcer.announce(String(localized: "history.cleared", defaultValue: "History cleared"))
            } label: {
                Text("history.clear", bundle: .main)
            }
            Button(role: .cancel) {} label: {
                Text("action.cancel", bundle: .main)
            }
            .keyboardShortcut(.defaultAction)
        } message: {
            Text("history.clear.confirm.message", bundle: .main)
        }
    }

    struct Day {
        let day: Date
        let events: [PurgeHistoryStore.Event]
    }

    /// Events grouped by calendar day, keeping the newest-first order.
    static func days(of events: [PurgeHistoryStore.Event], calendar: Calendar = .current) -> [Day] {
        var result: [Day] = []
        for event in events {
            let day = calendar.startOfDay(for: event.timestamp)
            if let last = result.last, last.day == day {
                result[result.count - 1] = Day(day: day, events: last.events + [event])
            } else {
                result.append(Day(day: day, events: [event]))
            }
        }
        return result
    }
}

struct PurgeHistoryRow: View {
    let event: PurgeHistoryStore.Event

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: event.succeeded ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .foregroundStyle(event.succeeded ? FPColor.ok : FPColor.err)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(event.zoneName ?? event.zoneID)
                    .font(.body.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Text(detailLine)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if case .failed(let message) = event.outcome {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(FPColor.err)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityText))
    }

    private var detailLine: String {
        var parts = [Self.kindText(event.kind),
                     event.timestamp.formatted(date: .omitted, time: .shortened)]
        if let label = event.accountLabel, !label.isEmpty { parts.append(label) }
        if let source = event.source, !source.isEmpty {
            parts.append(String(format: String(localized: "history.source", defaultValue: "via %@"), source))
        }
        return parts.joined(separator: " · ")
    }

    private var accessibilityText: String {
        let outcome = event.succeeded
            ? String(localized: "history.outcome.ok", defaultValue: "OK")
            : String(localized: "history.outcome.failed", defaultValue: "Failed")
        var text = "\(event.zoneName ?? event.zoneID), \(outcome), \(detailLine)"
        if case .failed(let message) = event.outcome { text += ". \(message)" }
        return text
    }

    static func kindText(_ kind: PurgeHistoryStore.Event.Kind) -> String {
        switch kind {
        case .everything:
            return String(localized: "ios.recent.everything", defaultValue: "Everything")
        case .urls(let n):
            return String(format: String(localized: "ios.recent.urls", defaultValue: "%lld URLs"), n)
        case .hosts(let n):
            return String(format: String(localized: "ios.recent.hosts", defaultValue: "%lld hosts"), n)
        case .described(let summary, _):
            return summary
        }
    }
}
