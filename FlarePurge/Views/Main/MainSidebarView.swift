import SwiftUI
import CloudflareKit
import EditionKit

struct MainSidebarView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.layoutStyle) private var layoutStyle
    @Environment(\.openSettingsAction) private var openSettingsAction
    // Never optional: the window always shows one section. With an optional
    // selection, ⌘-click on the selected row of the Mac sidebar deselected it;
    // the middle column fell back to the zones (`selection ?? .zones`) but the
    // inspector required `selection == .zones`, so it went blank and stayed
    // blank whatever zone was picked.
    @State private var selection: SidebarItem = .zones
    @State private var showAddAccount = false
    @State private var selectedZone: Zone?
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    enum SidebarItem: Hashable {
        case zones
        case history
        case settings
        /// A screen of the linked edition (`Slot.appDestinations`), by
        /// contribution ID.
        case edition(String)

        /// The section to show when the sidebar list proposes `proposed`.
        /// A list with an optional selection proposes `nil` when its row is
        /// deselected; that keeps the current section instead of leaving the
        /// window without one.
        static func resolve(current: SidebarItem, proposed: SidebarItem?) -> SidebarItem {
            proposed ?? current
        }
    }

    /// What the third column shows. Only the zones section has an inspector.
    enum InspectorContent: Equatable {
        case zone(Zone)
        case placeholder
        case none

        static func make(section: SidebarItem, selectedZone: Zone?) -> InspectorContent {
            guard section == .zones else { return .none }
            if let selectedZone { return .zone(selectedZone) }
            return .placeholder
        }
    }

    var body: some View {
        Group {
            if selection == .zones {
                NavigationSplitView(columnVisibility: $columnVisibility) {
                    sidebarColumn
                } content: {
                    mainContent
                        .navigationSplitViewColumnWidth(min: 360, ideal: 460, max: 620)
                } detail: {
                    inspector
                        .navigationSplitViewColumnWidth(min: 320, ideal: 420)
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                // History and Settings have no inspector: two columns, so the
                // right half of the iPad is not left empty and grey (U-16).
                NavigationSplitView(columnVisibility: $columnVisibility) {
                    sidebarColumn
                } detail: {
                    NavigationStack {
                        mainContent
                    }
                }
                .navigationSplitViewStyle(.balanced)
            }
        }
        .sheet(isPresented: $showAddAccount) {
            AddAccountSheet(isPresented: $showAddAccount)
        }
    }

    private var sidebarColumn: some View {
        sidebar
            #if os(macOS)
            .frame(minWidth: 220, idealWidth: 240)
            #endif
            .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 300)
    }

    @ViewBuilder
    private var sidebar: some View {
        sidebarList
            #if os(macOS)
            .listStyle(.sidebar)
            #endif
            .navigationTitle(Text("app.name", bundle: .main))
    }

    @ViewBuilder
    private var sidebarList: some View {
        #if os(macOS)
        // Non-optional selection: "a single row that cannot be deselected"
        // (List.init(selection:content:), macOS 13+).
        List(selection: $selection) {
            sidebarSections
        }
        #else
        // That initializer is macOS-only; elsewhere the optional binding
        // ignores a deselection.
        List(selection: Binding<SidebarItem?>(
            get: { selection },
            set: { selection = SidebarItem.resolve(current: selection, proposed: $0) }
        )) {
            sidebarSections
        }
        #endif
    }

    @ViewBuilder
    private var sidebarSections: some View {
        Section {
            ForEach(appState.accounts) { account in
                Button {
                    appState.switchToAccount(account)
                } label: {
                    APIAccountRow(
                        account: account,
                        isActive: account.id == appState.activeAccount?.id
                    )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(account.id == appState.activeAccount?.id ? [.isSelected] : [])
            }
            Button {
                showAddAccount = true
            } label: {
                Label {
                    Text("accounts.add", bundle: .main)
                        .foregroundStyle(.tint)
                } icon: {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(.tint)
                }
            }
            .buttonStyle(.plain)
        } header: {
            #if os(macOS)
            MonoTag(
                text: String(localized: "sidebar.apiAccounts",
                             defaultValue: "API accounts"),
                size: 10,
                color: FPColor.textMutedDim,
                prefix: nil
            )
            #else
            Text("sidebar.apiAccounts", bundle: .main)
            #endif
        }

        Section {
            NavigationLink(value: SidebarItem.zones) {
                Label {
                    Text("sidebar.zones", bundle: .main)
                } icon: {
                    Image(systemName: "globe")
                }
            }
            NavigationLink(value: SidebarItem.history) {
                Label {
                    Text("sidebar.history", bundle: .main)
                } icon: {
                    Image(systemName: "clock.arrow.circlepath")
                }
            }
            // Screens of the linked edition (none in the free edition).
            ForEach(destinations) { destination in
                if let launcher = destination.launcher {
                    NavigationLink(value: SidebarItem.edition(destination.id)) {
                        Label {
                            Text(launcher.title)
                        } icon: {
                            Image(systemName: launcher.systemImage)
                        }
                    }
                }
            }
            #if !os(macOS)
            NavigationLink(value: SidebarItem.settings) {
                Label {
                    Text("sidebar.settings", bundle: .main)
                } icon: {
                    Image(systemName: "gearshape")
                }
            }
            #endif
        } header: {
            #if os(macOS)
            MonoTag(
                text: String(localized: "sidebar.sections",
                             defaultValue: "Sections"),
                size: 10,
                color: FPColor.textMutedDim,
                prefix: nil
            )
            #else
            Text("sidebar.sections", bundle: .main)
            #endif
        }

        #if os(macOS)
        Section {
            Button {
                openSettingsAction()
            } label: {
                Label {
                    Text("sidebar.settings", bundle: .main)
                        .foregroundStyle(.primary)
                } icon: {
                    Image(systemName: "gearshape")
                }
            }
            .buttonStyle(.plain)
        }
        #endif
    }

    @ViewBuilder
    private var mainContent: some View {
        switch selection {
        case .zones:
            if layoutStyle == .desktop {
                ZoneTableView(selectedZone: $selectedZone)
            } else {
                ZoneListView(selectedZone: $selectedZone)
            }
        case .history:
            PurgeHistoryView()
        case .settings:
            SettingsView(onAddAccount: { showAddAccount = true })
        case .edition(let id):
            if let destination = destinations.first(where: { $0.id == id }) {
                destination.view
            } else {
                // The edition no longer offers it (entitlement changed).
                Color.clear
                    .onAppear { selection = .zones }
            }
        }
    }

    private var destinations: [Contribution] {
        appState.edition.contributions(for: .appDestinations)
    }

    @ViewBuilder
    private var inspector: some View {
        switch InspectorContent.make(section: selection, selectedZone: selectedZone) {
        case .zone(let zone):
            ZoneInspectorView(zone: zone)
        case .placeholder:
            InspectorPlaceholder()
        case .none:
            EmptyView()
        }
    }
}

private struct APIAccountRow: View {
    let account: StoredAccount
    let isActive: Bool

    var body: some View {
        HStack(spacing: 10) {
            #if os(macOS)
            Circle()
                .fill(isActive ? FPColor.accentText : Color.secondary.opacity(0.45))
                .frame(width: 7, height: 7)
            #else
            Image(systemName: isActive ? "circle.fill" : "circle")
                .foregroundStyle(isActive ? FPColor.accentText : Color.secondary)
                .font(.caption)
            #endif
            VStack(alignment: .leading, spacing: 1) {
                Text(account.label)
                    .font(.subheadline.weight(isActive ? .semibold : .regular))
                    .foregroundStyle(.primary)
                if let cfID = account.cloudflareAccountID {
                    Text(cfID)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

private struct InspectorPlaceholder: View {
    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                #if os(macOS)
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(FPColor.accentGlow)
                    .frame(width: 110, height: 110)
                    .blur(radius: 22)
                #endif
                ZStack {
                    Circle()
                        .fill(.primary.opacity(0.04))
                        .frame(width: 84, height: 84)
                    Image(systemName: "flame")
                        .fpFont(size: 36, weight: .regular)
                        #if os(macOS)
                        .foregroundStyle(FPColor.accentText)
                        #else
                        .foregroundStyle(FPColor.accentText)
                        #endif
                        .symbolRenderingMode(.hierarchical)
                }
            }
            VStack(spacing: 8) {
                #if os(macOS)
                MonoTag(text: String(localized: "mac.inspector.ready",
                                     defaultValue: "Ready"))
                #endif
                Text("inspector.placeholder", bundle: .main)
                    .fpFont(size: 18, weight: .semibold)
                    .foregroundStyle(.primary)
                Text("inspector.placeholder.subtitle", bundle: .main)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial)
    }
}
