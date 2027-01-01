import AppKit
import SwiftUI

struct WorkspaceShell: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let workspace: WorkspaceModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        layout
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            .workspaceWindowControls()
            .onAppear {
                workspace.attach {
                    openWindow(id: "workspace")
                    NSApp.activate()
                }
            }
    }

    var layout: some View {
        GeometryReader { proxy in
            let narrow = proxy.size.width < 740
            VStack(spacing: 0) {
                topNavigationBar(narrow: narrow)
                    .padding(.top, narrow ? 6 : 12)
                    .padding(.horizontal, narrow ? 8 : 24)
                    .padding(.bottom, 6)
                detail.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .environment(\.workspaceSize, proxy.size)
        }
        .buttonBorderShape(.capsule)
        .background { OrbitBackdrop() }
    }

    private func topNavigationBar(narrow: Bool) -> some View {
        GlassEffectContainer(spacing: 0) {
            HStack(spacing: narrow ? 6 : 12) {
                if !narrow {
                    HStack(spacing: 8) {
                        OrbitMark(size: 26)
                        Text("Orbit")
                            .font(.system(size: 16, weight: .semibold))
                            .tracking(-0.4)
                    }
                    .padding(.leading, 4)

                    Divider()
                        .frame(height: 18)
                        .opacity(0.35)
                }

                if narrow {
                    navigationItems(compact: true, iconsOnly: true)
                } else {
                    ViewThatFits(in: .horizontal) {
                        navigationItems(compact: false).fixedSize()
                        navigationItems(compact: true)
                    }
                }

                Divider()
                    .frame(height: 18)
                    .opacity(0.35)

                HStack(spacing: 8) {
                    Button {
                        workspace.notchEnabled.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(workspace.notchEnabled ? Color.orbitMint : .secondary.opacity(0.5))
                                .frame(width: 7, height: 7)
                            Image(systemName: workspace.activity.batterySymbol)
                                .foregroundStyle(Color.orbitMint)
                            Text(workspace.activity.batteryText)
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.88)
                        }
                        .padding(.horizontal, narrow ? 7 : 12)
                        .frame(height: 32)
                    }
                    .buttonStyle(NavigationControlStyle())
                    .accessibilityValue(workspace.activity.batteryText)
                    .accessibilityLabel(workspace.notchEnabled ? "Hide notch panel" : "Show notch panel")
                    .help(workspace.notchEnabled ? "Notch On (Click to hide)" : "Notch Off (Click to show)")

                    Button {
                        workspace.selected = .settings
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(workspace.selected == .settings ? Color.orbitAccent : .primary)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(NavigationControlStyle())
                    .help("Settings")
                    .accessibilityLabel("Settings")
                }
            }
            .padding(.horizontal, narrow ? 6 : 12)
            .padding(.vertical, narrow ? 5 : 7)
            .background {
                // Separate the bar from the moving glass so SwiftUI doesn't fuse them.
                GlassEffectContainer(spacing: 0) {
                    Color.clear.glassEffect(.regular, in: .capsule)
                }
                .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private func navigationItems(compact: Bool, iconsOnly: Bool = false) -> some View {
        HStack(spacing: iconsOnly ? 2 : 4) {
            ForEach(WorkspacePage.primary) { page in
                TopNavItem(
                    title: page == .overview ? "Home" : page.title,
                    icon: page == .overview ? "house.fill" : page.icon,
                    selected: workspace.selected == page,
                    compact: compact,
                    iconsOnly: iconsOnly
                ) {
                    workspace.selected = page
                }
                .anchorPreference(key: TabBounds.self, value: .bounds) { [page: $0] }
            }
        }
        .backgroundPreferenceValue(TabBounds.self) { bounds in
            GeometryReader { proxy in
                if let anchor = bounds[workspace.selected] {
                    let rect = proxy[anchor]
                    // Keep the glass in its own layer below the labels during the glide.
                    GlassEffectContainer(spacing: 0) {
                        Color.clear
                            .glassEffect(.regular.tint(.blue.opacity(0.55)).interactive(), in: .capsule)
                    }
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
                    .animation(reduceMotion ? nil : .timingCurve(0.25, 0.8, 0.25, 1, duration: 0.46),
                               value: workspace.selected)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch workspace.selected {
        case .overview: OverviewView(workspace: workspace)
        case .teleprompter: PrompterView(prompter: workspace.prompter)
        case .notch: NotchSettingsView(workspace: workspace)
        case .gestures: GesturesView(controller: workspace.gestures)
        case .cleanup: CleanupView(model: workspace.cleanup)
        case .downloads: DownloadsView(manager: workspace.downloads)
        case .drift: DriftWindowView(model: workspace.drift)
        case .settings: OrbitSettingsView(workspace: workspace)
        }
    }
}

private struct TopNavItem: View {
    let title: String
    let icon: String
    let selected: Bool
    let compact: Bool
    let iconsOnly: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                if !iconsOnly && (!compact || selected) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                }
            }
            .foregroundStyle(.primary.opacity(selected ? 1 : 0.82))
            .padding(.horizontal, iconsOnly ? 0 : 11)
            .padding(.vertical, 6)
            .frame(width: iconsOnly ? 33 : nil, height: iconsOnly ? 32 : nil)
            .background {
                if hovering && !selected {
                    Capsule().fill(.primary.opacity(0.08))
                }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct OrbitSettingsView: View {
    @Bindable var workspace: WorkspaceModel

    var body: some View {
        @Bindable var gestures = workspace.gestures

        WorkspaceScroll {
            WorkspaceHeader(title: "Settings")
            OrbitStack(below: 900, alignment: .top) {
                OrbitCard {
                    VStack(alignment: .leading, spacing: 13) {
                        OrbitSectionTitle(title: "Appearance")
                        Picker("Interface appearance", selection: $workspace.appearance) {
                            ForEach(OrbitAppearance.allCases) {
                                Text($0.rawValue.capitalized).tag($0)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(maxWidth: 350)
                    }
                }
                OrbitCard {
                    VStack(alignment: .leading, spacing: 12) {
                        OrbitSectionTitle(title: "Panels and gestures")
                        Toggle("Show the notch panel", isOn: $workspace.notchEnabled)
                        Toggle("Enable trackpad edge gestures", isOn: $gestures.enabled)
                    }
                    .toggleStyle(OrbitSwitch())
                }
            }
            OrbitStack(below: 900, alignment: .top) {
                OrbitCard {
                    VStack(alignment: .leading, spacing: 12) {
                        OrbitSectionTitle(title: "App behavior")
                        Toggle("Launch Orbit at login", isOn: $workspace.launchAtLogin)
                        Toggle("Hide Dock icon (run in menu bar)", isOn: $workspace.hideDockIcon)
                    }
                    .toggleStyle(OrbitSwitch())
                }
                OrbitCard {
                    VStack(alignment: .leading, spacing: 12) {
                        OrbitSectionTitle(title: "About Orbit")
                        Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0")")
                            .foregroundStyle(.secondary)
                        if let licenses = Bundle.main.resourceURL?.appending(path: "Licenses") {
                            Button("Open source acknowledgments") { NSWorkspace.shared.open(licenses) }
                                .buttonStyle(.glass)
                        }
                    }
                }
            }
        }
    }
}

// Keep a single indicator outside the native buttons so their press transactions
// cannot interrupt the glide. Resolve the destination in the current row's layout.
private struct TabBounds: PreferenceKey {
    static let defaultValue: [WorkspacePage: Anchor<CGRect>] = [:]
    static func reduce(value: inout [WorkspacePage: Anchor<CGRect>],
                       nextValue: () -> [WorkspacePage: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, next in next })
    }
}

private struct NavigationControlStyle: ButtonStyle {
    @Environment(\.colorScheme) private var scheme
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            .background {
                Capsule()
                    .fill(scheme == .dark ? Color.ink : Color(nsColor: .windowBackgroundColor))
                    .overlay(Capsule().fill(.primary.opacity(configuration.isPressed ? 0.18 : hovered ? 0.12 : 0.056)))
                    .overlay(Capsule().strokeBorder(.primary.opacity(0.1)))
            }
            .contentShape(Capsule())
            .onHover { hovered = $0 }
    }
}
