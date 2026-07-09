import SwiftUI
import CloudflareKit

struct MainSidebarView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.layoutStyle) private var layoutStyle
    @Environment(\.openSettingsAction) private var openSettingsAction
    @State private var selection: SidebarItem? = .zones
    @State private var showAddAccount = false
    @State private var selectedZone: Zone?
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    enum SidebarItem: Hashable {
        case zones
        case settings
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebar
                #if os(macOS)
                .frame(minWidth: 220, idealWidth: 240)
                #endif
                .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 300)
        } content: {
            mainContent
                .navigationSplitViewColumnWidth(min: 360, ideal: 460, max: 620)
        } detail: {
            inspector
                .navigationSplitViewColumnWidth(min: 320, ideal: 420)
        }
        .navigationSplitViewStyle(.balanced)
        .sheet(isPresented: $showAddAccount) {
            AddAccountSheet(isPresented: $showAddAccount)
        }
    }

    @ViewBuilder
    private var sidebar: some View {
        List(selection: $selection) {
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
        #if os(macOS)
        .listStyle(.sidebar)
        #endif
        .navigationTitle(Text("app.name", bundle: .main))
    }

    @ViewBuilder
    private var mainContent: some View {
        switch selection ?? .zones {
        case .zones:
            if layoutStyle == .desktop {
                ZoneTableView(selectedZone: $selectedZone)
            } else {
                ZoneListView(selectedZone: $selectedZone)
            }
        case .settings:
            SettingsView(onAddAccount: { showAddAccount = true })
        }
    }

    @ViewBuilder
    private var inspector: some View {
        if selection == .zones, let selectedZone {
            ZoneInspectorView(zone: selectedZone)
        } else if selection == .zones {
            InspectorPlaceholder()
        } else {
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
                .fill(isActive ? FPColor.accent : Color.secondary.opacity(0.45))
                .frame(width: 7, height: 7)
            #else
            Image(systemName: isActive ? "circle.fill" : "circle")
                .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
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
                        .font(.scaled(size: 36, weight: .regular))
                        #if os(macOS)
                        .foregroundStyle(FPColor.accent.opacity(0.85))
                        #else
                        .foregroundStyle(Color.accentColor.opacity(0.85))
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
                    .font(.scaled(size: 18, weight: .semibold))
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
