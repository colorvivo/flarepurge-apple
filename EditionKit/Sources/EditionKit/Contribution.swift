import SwiftUI

/// A view an edition adds to a `Slot`.
///
/// The view is type-erased because the app cannot know the concrete types of
/// the edition it is linked with.
public struct Contribution: Identifiable {
    /// How the app offers a contribution that opens on demand: the app draws
    /// the entry point with its own style (an action card, a row) and shows
    /// `view` in a sheet when it is chosen.
    public struct Launcher {
        public let title: LocalizedStringResource
        public let subtitle: LocalizedStringResource
        /// Label of the call to action on the card, e.g. "Open".
        public let actionLabel: LocalizedStringResource
        /// SF Symbol name.
        public let systemImage: String

        public init(
            title: LocalizedStringResource,
            subtitle: LocalizedStringResource,
            actionLabel: LocalizedStringResource,
            systemImage: String
        ) {
            self.title = title
            self.subtitle = subtitle
            self.actionLabel = actionLabel
            self.systemImage = systemImage
        }
    }

    /// Stable identifier, unique within a slot.
    public let id: String
    public let view: AnyView
    /// When set, the app shows an entry point and presents `view` on demand
    /// instead of inline.
    public let launcher: Launcher?

    public init<Content: View>(id: String, @ViewBuilder content: () -> Content) {
        self.id = id
        self.view = AnyView(content())
        self.launcher = nil
    }

    public init<Content: View>(id: String, launcher: Launcher, @ViewBuilder content: () -> Content) {
        self.id = id
        self.view = AnyView(content())
        self.launcher = launcher
    }
}

/// Shows the contributions of a slot, in order. Shows nothing for an empty
/// list, so the app can host a slot unconditionally. Contributions with a
/// launcher are skipped: the app presents those itself.
public struct ContributionList: View {
    private let contributions: [Contribution]

    public init(_ contributions: [Contribution]) {
        self.contributions = contributions
    }

    public var body: some View {
        ForEach(contributions.filter { $0.launcher == nil }) { contribution in
            contribution.view
        }
    }
}
