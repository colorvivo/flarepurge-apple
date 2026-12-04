import SwiftUI
import CloudflareKit

/// Shown while a purge waits out Cloudflare's rate limit (on the Free plan,
/// purge everything/host refills at 5 a minute per account from a bucket of
/// 25, so it only shows after a burst): a countdown, and a button to stop waiting.
/// The purge resumes on its own when the countdown ends; stopping leaves
/// what wasn't sent ready to retry. Nothing is shown when nothing waits.
struct PurgeWaitBanner: View {
    @Environment(AppState.self) private var appState
    /// What "Stop waiting" does. By default it ends every wait; a screen
    /// that runs several purges (bulk) passes its own stop.
    var onCancel: (() -> Void)?

    var body: some View {
        if let resumeAt = appState.purgeWaiter.resumeAt {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                content(seconds: Self.secondsLeft(until: resumeAt, now: context.date))
            }
            .onAppear {
                Announcer.announce(Self.accessibilityText(seconds: Self.secondsLeft(until: resumeAt, now: Date())))
            }
            .transition(.opacity)
        }
    }

    private func content(seconds: Int) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "hourglass")
                .font(.body.weight(.semibold))
                .foregroundStyle(FPColor.accentText)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("purgeWait.title", bundle: .main)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(FPColor.accentText)
                Text(String(format: String(localized: "purgeWait.resumesIn",
                                           defaultValue: "Resuming automatically in %@"),
                            Self.clock(seconds)))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.primary)
                Text("purgeWait.detail", bundle: .main)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Self.accessibilityText(seconds: seconds))
            Spacer(minLength: 0)
            Button {
                if let onCancel { onCancel() } else { appState.purgeWaiter.cancelAll() }
            } label: {
                Text("purgeWait.stop", bundle: .main)
                    .font(.footnote.weight(.semibold))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.bordered)
            .accessibilityHint(Text("purgeWait.stop.hint", bundle: .main))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(FPColor.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .background(FPColor.bg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(FPColor.accent.opacity(0.45), lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
    }

    static func secondsLeft(until date: Date, now: Date) -> Int {
        max(0, Int(date.timeIntervalSince(now).rounded(.up)))
    }

    /// "0:42", "2:05".
    static func clock(_ seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
    }

    static func accessibilityText(seconds: Int) -> String {
        String(format: String(localized: "purgeWait.a11y",
                              defaultValue: "Cloudflare's rate limit was reached. The purge resumes automatically in %lld seconds."),
               seconds)
    }
}

/// Where the countdown of a purge started outside a sheet shows, without
/// covering the navigation bar or a button. On iPhone, at the top of each
/// screen of the zones tab as an inset (the screen moves down while it
/// shows; an inset on the tab view doesn't reach inside its navigation
/// stacks). On iPad and Mac, a card floating at the bottom of the window,
/// over the empty end of the content and above the status bar.
struct PurgeWaitInset: ViewModifier {
    enum Level { case root, screen }
    let level: Level
    @Environment(AppState.self) private var appState
    @Environment(\.layoutStyle) private var layoutStyle

    func body(content: Content) -> some View {
        Group {
            switch level {
            case .screen:
                content.safeAreaInset(edge: .top, spacing: 0) {
                    if shows {
                        PurgeWaitBanner()
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity)
                            .background(FPColor.iOS.bg)
                    }
                }
            case .root:
                content.overlay(alignment: .bottom) {
                    if shows {
                        PurgeWaitBanner()
                            .frame(maxWidth: 560)
                            .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 44)
                    }
                }
            }
        }
        .animation(.default, value: shows)
    }

    private var shows: Bool {
        guard appState.presentedPurgeSheets == 0, appState.purgeWaiter.isWaiting else { return false }
        return (layoutStyle == .compact) == (level == .screen)
    }
}

extension View {
    func purgeWaitInset(_ level: PurgeWaitInset.Level) -> some View {
        modifier(PurgeWaitInset(level: level))
    }
}
