import SwiftUI
import UniformTypeIdentifiers

struct NotchOverlayView: View {
    let workspace: WorkspaceModel
    let presentation: NotchPresentation
    let open: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dropTargeted = false
    @State private var minutes = 20
    @FocusState private var noteFocused: Bool
    @Namespace private var tabSelection

    var body: some View {
        let geometry = presentation.geometry
        let expanded = presentation.showsControls
        let size = expanded ? geometry.expandedSize : geometry.compactSize
        let isPill = workspace.notchShapeStyle.isPill(hasCutout: geometry.hasCutout)
        let shape: AnyShape = isPill
            ? AnyShape(DynamicIslandPillShape(cornerRadius: expanded ? 24 : 16))
            : AnyShape(NotchShape(
                expanded: expanded,
                minimalistic: workspace.notchMinimalistic,
                topRadius: expanded ? workspace.notchTopRadius : 6,
                bottomRadius: expanded ? workspace.notchBottomRadius : 14
            ))

        ZStack(alignment: .top) {
            Button(action: open) {
                compact
                    .frame(width: geometry.compactSize.width, height: geometry.compactSize.height)
                    .contentShape(shape)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open Orbit notch")
            .opacity(expanded ? 0 : 1)
            .accessibilityHidden(expanded)
            .allowsHitTesting(!expanded)

            controls
                .frame(width: geometry.expandedSize.width, height: geometry.expandedSize.height, alignment: .top)
                .opacity(expanded ? 1 : 0)
                .accessibilityHidden(!expanded)
                .allowsHitTesting(expanded)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background {
            if workspace.notchUseLiquidGlass {
                Color.clear.glassEffect(.regular, in: shape)
            }
            shape.fill(.black.opacity(workspace.notchUseLiquidGlass && expanded ? 0.78 : 1))
        }
        .overlay {
            if expanded {
                shape.stroke(dropTargeted && workspace.notchEnableShelf ? Color.orbitCyan : .white.opacity(0.18),
                             lineWidth: dropTargeted ? 3 : 1)
                    .allowsHitTesting(false)
            }
        }
        .clipShape(shape)
        .contentShape(shape)
        .shadow(color: .black.opacity(expanded ? 0.55 : (isPill ? 0.35 : 0)), radius: 9, y: 5)
        .padding(.top, isPill ? 6 : 0)
        .animation(reduceMotion || presentation.isPreviewingSize ? nil :
                   .spring(response: expanded ? 0.42 : 0.45, dampingFraction: 1), value: expanded)
        .frame(width: geometry.windowFrame.width, height: geometry.windowFrame.height, alignment: .top)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .accessibilityIdentifier("OrbitNotch")
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            guard workspace.notchEnableShelf else { return false }
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    DispatchQueue.main.async {
                        workspace.activity.addShelfURL(url)
                        workspace.notchTab = .shelf
                    }
                }
            }
            return true
        }
        .onChange(of: presentation.isExpanded) { _, isExpanded in
            if isExpanded { workspace.gestures.updatePermissions() }
            if workspace.notchHaptics { Haptics.shared.tick(.light) }
        }
        .onChange(of: activeTab) { _, tab in
            if tab != .notes { workspace.notchPanel.endNoteEditing() }
        }
    }

    private var compact: some View {
        let cutoutWidth = presentation.geometry.cutoutWidth
        return HStack(spacing: 0) {
            HStack(spacing: 4) {
                Image(systemName: "circle.dotted.circle")
                    .foregroundStyle(Color.orbitAccent)
                if workspace.notchShowTimer && workspace.activity.timerRunning {
                    Text(workspace.activity.timerText)
                } else if cutoutWidth == 0 {
                    Text("Orbit")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Color.clear.frame(width: cutoutWidth)
                .accessibilityHidden(true)

            HStack(spacing: 4) {
                if workspace.notchShowDownloads && workspace.downloads.activeCount > 0 {
                    Label(workspace.downloads.activeCount.formatted(), systemImage: "arrow.down")
                        .foregroundStyle(Color.orbitBlue)
                } else if workspace.notchShowBattery && workspace.activity.batteryLevel != nil {
                    Text(workspace.activity.batteryText)
                }
                if workspace.notchShowBattery {
                    Image(systemName: workspace.activity.batterySymbol)
                        .foregroundStyle(Color.orbitMint)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.system(size: 11, weight: .semibold))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, 12)
        .accessibilityElement(children: .combine)
    }

    private var activeTab: NotchTab {
        workspace.availableNotchTabs.contains(workspace.notchTab) ? workspace.notchTab : .home
    }

    private var controls: some View {
        let geometry = presentation.geometry
        let pill = workspace.notchShapeStyle.isPill(hasCutout: geometry.hasCutout)
        // The notch shoulders occupy real space inside the panel's frame.
        let inset = pill ? 14 : workspace.notchTopRadius + 12
        let wide = geometry.expandedSize.width - 2 * inset >= 500
        return VStack(spacing: 8) {
            HStack(spacing: 5) {
                Group {
                    if presentation.isEditingNote {
                        Button(action: workspace.notchPanel.endNoteEditing) {
                            HStack(spacing: 3) {
                                Image(systemName: "checkmark")
                                if wide { Text("Done") }
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: wide ? 60 : 26, height: 26)
                            .background(.white.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Finish editing note")
                        .help("Done (Esc)")
                    } else {
                        HStack(spacing: 5) {
                            OrbitMark(size: 19)
                            if wide { Text("Orbit").font(.system(size: 12, weight: .semibold)) }
                        }
                    }
                }
                .frame(width: wide ? 66 : 28, alignment: .leading)

                Spacer(minLength: 0)
                HStack(spacing: 2) {
                    ForEach(workspace.availableNotchTabs) { tab in
                        let selected = activeTab == tab
                        Button {
                            workspace.notchTab = tab
                            if tab == .notes { workspace.notchPanel.beginNoteEditing() }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: tab.icon)
                                    .font(.system(size: 12, weight: .semibold))
                                if selected && wide {
                                    Text(tab.rawValue).font(.system(size: 11, weight: .semibold))
                                }
                            }
                            .foregroundStyle(selected ? .white : .white.opacity(0.68))
                            .frame(minWidth: wide ? 34 : 29, minHeight: 26)
                            .padding(.horizontal, selected && wide ? 10 : 0)
                            .background {
                                if selected {
                                    Capsule().fill(Color.indigo.gradient)
                                        .matchedGeometryEffect(id: "tab", in: tabSelection)
                                }
                            }
                            .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .help(tab.rawValue)
                        .accessibilityLabel(tab.rawValue)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(3)
                .background(.white.opacity(0.075), in: Capsule())
                .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.12), value: activeTab)
                Spacer(minLength: 0)

                Button {
                    workspace.notchPanel.endNoteEditing()
                    workspace.navigate(.notch)
                } label: {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 26, height: 26)
                        .background(.white.opacity(0.09), in: Circle())
                }
                .buttonStyle(.plain)
                .help("Open notch settings")
                .accessibilityLabel("Open notch settings")
                .frame(width: wide ? 66 : 28, alignment: .trailing)
            }
            .frame(height: 32)

            tabContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, inset)
        .padding(.top, geometry.controlTopPadding)
        .padding(.bottom, 14)
        .foregroundStyle(.white)
        .controlSize(.small)
    }

    @ViewBuilder
    private var tabContent: some View {
        switch activeTab {
        case .home:
            homeTab
        case .shelf:
            shelfTab
        case .timer:
            NotchCard(padding: 5) {
                VStack(spacing: 4) {
                    TimerControls(activity: workspace.activity, inPanel: true)
                    Toggle("Play chime when timer finishes", isOn: Binding(
                        get: { workspace.activity.timerSoundEnabled },
                        set: { workspace.activity.timerSoundEnabled = $0 }
                    ))
                    .toggleStyle(OrbitSwitch())
                    .font(.system(size: 11))
                }
                .frame(maxWidth: .infinity)
            }
        case .clipboard:
            clipboardTab
        case .notes:
            NotchCard(padding: 8) {
                TextEditor(text: Binding(
                    get: { workspace.activity.quickNote },
                    set: { workspace.activity.quickNote = $0 }
                ))
                .font(.system(size: 13))
                .foregroundStyle(.white)
                .tint(Color.orbitAccent)
                .scrollContentBackground(.hidden)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .focused($noteFocused)
                .accessibilityLabel("Quick note")
                .onExitCommand { workspace.notchPanel.endNoteEditing() }
                .task(id: presentation.isEditingNote) {
                    noteFocused = presentation.isEditingNote
                }
                .overlay(alignment: .topLeading) {
                    if workspace.activity.quickNote.isEmpty {
                        Text(presentation.isEditingNote ? "Write a quick note…" : "Click to write a quick note…")
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.62))
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .overlay {
                    if !presentation.isEditingNote {
                        Button(action: workspace.notchPanel.beginNoteEditing) {
                            Color.clear.contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Edit quick note")
                    }
                }
            }
        case .stats:
            HStack(spacing: 5) {
                notchStatCard("Battery", workspace.activity.batteryText, workspace.activity.batterySymbol, .orbitMint)
                notchStatCard("CPU", workspace.activity.cpuText, "cpu", .orbitAccent)
                notchStatCard("Memory", workspace.activity.memoryText, "memorychip", .orbitBlue)
                notchStatCard("Storage", workspace.activity.storageText, "internaldrive", .orbitCyan)
            }
        case .colorPicker:
            NotchCard {
                HStack(spacing: 14) {
                    Button("Pick Screen Color", systemImage: "eyedropper") {
                        workspace.activity.pickScreenColor()
                    }
                    .buttonStyle(NotchActionStyle())
                    if let hex = workspace.activity.pickedColorHex {
                        Text("\(hex) · copied")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func notchStatCard(_ title: String, _ value: String, _ icon: String, _ color: Color) -> some View {
        NotchCard(padding: 4) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(color)
                Text(value)
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(title)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var roomy: Bool {
        let geometry = presentation.geometry
        return geometry.expandedSize.width >= 550 &&
            geometry.expandedSize.height - geometry.compactSize.height >= 180
    }

    private var homeTab: some View {
        HStack(spacing: 7) {
            NotchCard(padding: 6) {
                VStack(alignment: .leading, spacing: roomy ? 8 : 4) {
                    if workspace.notchShowBattery && workspace.activity.batteryLevel != nil {
                        metric(workspace.activity.batterySymbol, "Battery", workspace.activity.batteryText, .orbitMint)
                    } else {
                        metric("memorychip", "Memory", workspace.activity.memoryText, .orbitBlue)
                    }
                    if workspace.notchShowCPU {
                        metric("cpu", "CPU", workspace.activity.cpuText, .orbitAccent)
                    }
                    if roomy && workspace.notchShowBattery && workspace.activity.batteryLevel != nil {
                        metric("memorychip", "Memory", workspace.activity.memoryText, .orbitBlue)
                    }
                    if workspace.notchShowDownloads, let transfer = workspace.downloads.currentTransfer {
                        Button { workspace.navigate(.downloads) } label: {
                            metric("arrow.down.circle", "Download",
                                   transfer.fraction?.formatted(.percent.precision(.fractionLength(0))) ?? "Active", .orbitBlue)
                        }
                        .buttonStyle(.plain)
                        .help(transfer.name)
                    } else {
                        metric("internaldrive", "Free", workspace.activity.storageText, .orbitCyan)
                    }
                }
                .padding(.horizontal, roomy ? 9 : 3)
            }

            if workspace.notchShowMedia {
                NotchCard(padding: 5) {
                    VStack(spacing: roomy ? 14 : 7) {
                        sectionTitle("Media", "waveform", .orbitAccent)
                        if workspace.gestures.hasAccessibility {
                            HStack(spacing: 3) {
                                transport("backward.fill", "Previous", .previous)
                                transport("playpause.fill", "Play or pause", .playPause)
                                transport("forward.fill", "Next", .next)
                            }
                        } else {
                            Button { workspace.gestures.requestAccessibility() } label: {
                                Text("Enable media")
                                    .font(.system(size: roomy ? 12 : 10, weight: .semibold))
                                    .padding(.horizontal, 7)
                                    .frame(height: roomy ? 32 : 25)
                                    .background(Color.orbitAccent.opacity(0.2), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .help("Allow Accessibility access for media controls")
                        }
                    }
                }
            }

            NotchCard(padding: 5) {
                VStack(spacing: roomy ? 14 : 7) {
                    sectionTitle("Timer", "timer", .orbitAmber)
                    HStack(spacing: 5) {
                        if workspace.activity.timerRunning {
                            Text(workspace.activity.timerText)
                                .monospacedDigit()
                                .minimumScaleFactor(0.75)
                        } else {
                            Menu {
                                ForEach([1, 5, 10, 15, 20, 25, 30, 45, 60], id: \.self) { value in
                                    Button("\(value) min") { minutes = value }
                                }
                            } label: {
                                HStack(spacing: 3) {
                                    Text("\(minutes)m")
                                    Image(systemName: "chevron.down").font(.system(size: 8))
                                }
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .fixedSize()
                            .accessibilityLabel("Timer duration")
                        }
                        Button {
                            if workspace.activity.timerRunning { workspace.activity.stopTimer() }
                            else { workspace.activity.startTimer(minutes: minutes) }
                        } label: {
                            Image(systemName: workspace.activity.timerRunning ? "stop.fill" : "play.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.black)
                                .frame(width: roomy ? 34 : 25, height: roomy ? 34 : 25)
                                .background(Color.orbitAmber, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(workspace.activity.timerRunning ? "Stop timer" : "Start timer")
                    }
                    .font(.system(size: roomy ? 16 : 12, weight: .semibold, design: .rounded))
                }
            }
        }
        .lineLimit(1)
    }

    private func sectionTitle(_ title: String, _ symbol: String, _ tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).foregroundStyle(tint)
            Text(title).foregroundStyle(.white.opacity(0.8))
        }
        .font(.system(size: roomy ? 12 : 10, weight: .semibold))
    }

    private func metric(_ symbol: String, _ title: String, _ value: String, _ tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).frame(width: 15).foregroundStyle(tint)
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text(title).foregroundStyle(.white.opacity(0.68))
                    Spacer(minLength: 3)
                    Text(value)
                }
                HStack { Spacer(minLength: 0); Text(value).minimumScaleFactor(0.75) }
            }
        }
        .font(.system(size: roomy ? 12 : 10, weight: .medium))
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(value)")
    }

    private func transport(_ icon: String, _ title: String, _ command: MediaKeyController.Command) -> some View {
        Button { workspace.gestures.sendMedia(command) } label: {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .bold))
                .frame(width: roomy ? 34 : 25, height: roomy ? 34 : 25)
                .background(.white.opacity(command == .playPause ? 0.18 : 0.06), in: Circle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }

    private var shelfTab: some View {
        NotchCard {
            if workspace.activity.shelfItems.isEmpty {
                VStack(spacing: 5) {
                    Image(systemName: "tray.and.arrow.down")
                        .font(.system(size: 16))
                        .foregroundStyle(.secondary)
                    Text("Drop files onto the notch to keep them handy.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(workspace.activity.shelfItems) { item in
                            HStack(spacing: 6) {
                                Button {
                                    NSWorkspace.shared.activateFileViewerSelecting([item.url])
                                } label: {
                                    Label(item.name, systemImage: "doc")
                                        .font(.system(size: 11))
                                        .lineLimit(1)
                                }
                                .buttonStyle(NotchActionStyle())
                                Button {
                                    workspace.activity.removeShelfItem(item)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private var clipboardTab: some View {
        NotchCard(padding: 10) {
            if !workspace.activity.capturesClipboard {
                VStack {
                    Button("Enable Clipboard History") {
                        workspace.activity.capturesClipboard = true
                    }
                    .buttonStyle(NotchActionStyle())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if workspace.activity.clips.isEmpty {
                Text("Copied text will appear here.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(workspace.activity.clips.prefix(6)) { clip in
                            Button {
                                workspace.activity.copy(clip)
                            } label: {
                                HStack {
                                    Text(clip.text.replacingOccurrences(of: "\n", with: " "))
                                        .font(.system(size: 11))
                                        .lineLimit(1)
                                    Spacer()
                                    Image(systemName: "doc.on.doc")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}

private struct NotchActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.indigo.opacity(configuration.isPressed ? 0.45 : 0.85), in: Capsule())
    }
}

private struct NotchCard<Content: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LinearGradient(colors: [.white.opacity(0.105), .white.opacity(0.045)], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Color.white.opacity(0.1), lineWidth: 0.7)
                    .allowsHitTesting(false)
            }
    }
}

struct NotchSettingsView: View {
    @Environment(\.workspaceSize) private var size
    @Bindable var workspace: WorkspaceModel

    var body: some View {
        @Bindable var activity = workspace.activity

        WorkspaceScroll {
            WorkspaceHeader(title: "Notch", subtitle: "Keep your system status and quick controls beside the camera.") {
                Toggle("Show notch", isOn: $workspace.notchEnabled)
                    .toggleStyle(OrbitSwitch())
            }

            OrbitCard {
                VStack(alignment: .leading, spacing: 12) {
                    OrbitSectionTitle(title: "Shape & Appearance")
                    OrbitStack(below: 560, spacing: 12, rowSpacing: 6) {
                        Text("Shape style").accessibilityHidden(true)
                        Picker("Shape style", selection: $workspace.notchShapeStyle) {
                            ForEach(NotchShapeStyle.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    OrbitWrap(spacing: 18) {
                        Toggle("Liquid Glass surface", isOn: $workspace.notchUseLiquidGlass)
                        Toggle("Minimalistic mode", isOn: $workspace.notchMinimalistic)
                        Toggle("Haptic feedback", isOn: $workspace.notchHaptics)
                    }
                    .toggleStyle(OrbitSwitch())

                    OrbitStack(below: 760, spacing: 20) {
                        sizeSlider("Width", value: $workspace.notchDimensions.width, in: workspace.notchDimensions.widthRange)
                        sizeSlider("Height", value: $workspace.notchDimensions.height, in: workspace.notchDimensions.heightRange)
                    }

                    OrbitStack(below: 760, spacing: 20) {
                        sizeSlider("Top radius", value: $workspace.notchTopRadius, in: 4...36)
                        sizeSlider("Bottom radius", value: $workspace.notchBottomRadius, in: 8...40)
                    }

                    if !workspace.notchEnabled {
                        Text("Turn on Show notch to preview changes as you drag.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            OrbitCard {
                VStack(alignment: .leading, spacing: 12) {
                    OrbitSectionTitle(title: "Notch Tabs")
                    OrbitWrap(spacing: 18) {
                        Toggle("Shelf", isOn: $workspace.notchEnableShelf)
                        Toggle("Timer", isOn: $workspace.notchEnableTimerTab)
                        Toggle("Clipboard", isOn: $workspace.notchEnableClipboardTab)
                        Toggle("Notes", isOn: $workspace.notchEnableNotes)
                        Toggle("Stats", isOn: $workspace.notchEnableStats)
                        Toggle("Color Picker", isOn: $workspace.notchEnableColorPicker)
                    }
                    .toggleStyle(OrbitSwitch())
                }
            }

            OrbitCard {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Open notch", selection: $workspace.notchOpensOnHover) {
                        Text("On hover").tag(true)
                        Text("On click").tag(false)
                    }
                    .pickerStyle(.segmented)

                    if workspace.notchOpensOnHover {
                        HStack {
                            Slider(value: $workspace.notchHoverDelay, in: 0...1, step: 0.02) {
                                Text("Hover delay")
                            }
                            Text("\(Int((workspace.notchHoverDelay * 1_000).rounded())) ms")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }

                    Divider()
                    OrbitWrap(spacing: 18) {
                        Toggle("Show timer in notch", isOn: $workspace.notchShowTimer)
                        Toggle("Show battery in notch", isOn: $workspace.notchShowBattery)
                        Toggle("Show active downloads", isOn: $workspace.notchShowDownloads)
                    }
                    .toggleStyle(OrbitSwitch())
                    OrbitWrap(spacing: 18) {
                        Toggle("Show CPU in expanded notch", isOn: $workspace.notchShowCPU)
                        Toggle("Show media controls in notch", isOn: $workspace.notchShowMedia)
                    }
                    .toggleStyle(OrbitSwitch())
                }
            }

            GlassEffectContainer(spacing: 14) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14),
                                         count: size.width < 860 ? 2 : 4), spacing: 14) {
                    stat("Battery", workspace.activity.batteryText, workspace.activity.batterySymbol, .orbitMint)
                    stat("CPU", workspace.activity.cpuText, "cpu", .orbitAccent)
                    stat("Memory", workspace.activity.memoryText, "memorychip", .orbitBlue)
                    stat("Free storage", workspace.activity.storageText, "internaldrive", .orbitCyan)
                }
            }

            OrbitStack(below: 790, spacing: 14, alignment: .top) {
                OrbitCard {
                    VStack(alignment: .leading, spacing: 13) {
                        OrbitSectionTitle(title: "Timer")
                        TimerControls(activity: workspace.activity)
                        Toggle("Play chime when timer finishes", isOn: $activity.timerSoundEnabled)
                            .toggleStyle(OrbitSwitch())
                    }
                }

                OrbitCard {
                    VStack(alignment: .leading, spacing: 13) {
                        OrbitSectionTitle(title: "Media controls")
                        MediaButtons(controller: workspace.gestures)
                        if !workspace.gestures.hasAccessibility {
                            Button("Allow Accessibility…") { workspace.gestures.requestAccessibility() }
                                .buttonStyle(.link)
                        }
                    }
                }
            }

            OrbitCard {
                VStack(alignment: .leading, spacing: 13) {
                    OrbitStack(below: 720) {
                        OrbitSectionTitle(title: "Clipboard history")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        OrbitPicker("Max items", selection: $activity.clipboardLimit,
                                    options: [10, 15, 25, 50]) { "\($0) items" }
                        .fixedSize()
                        Toggle("Remember copied text", isOn: $activity.capturesClipboard)
                            .toggleStyle(OrbitSwitch())
                    }
                    if workspace.activity.capturesClipboard && !workspace.activity.clips.isEmpty {
                        ForEach(workspace.activity.clips) { clip in
                            HStack(spacing: 12) {
                                Text(clip.text.replacingOccurrences(of: "\n", with: " "))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Spacer()
                                Button {
                                    workspace.activity.copy(clip)
                                } label: {
                                    Label("Copy", systemImage: "document.on.document")
                                }
                                .buttonStyle(.glass)
                            }
                        }
                        Button("Clear History") { workspace.activity.clearClipboardHistory() }
                            .buttonStyle(.glass)
                    } else {
                        Text(workspace.activity.capturesClipboard
                             ? "New text you copy will appear here."
                             : "Keep up to 15 copied text items in memory while Orbit is open.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .onAppear { workspace.gestures.updatePermissions() }
        .onDisappear { workspace.notchPanel.endSizePreview() }
    }

    private func sizeSlider(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>) -> some View {
        let points = Binding(get: { value.wrappedValue }, set: { newValue in
            let rounded = newValue.rounded()
            if rounded != value.wrappedValue { value.wrappedValue = rounded }
        })
        return Slider(value: points, in: range) {
            Text("\(title) \(Int(points.wrappedValue)) pt")
                .monospacedDigit()
                .frame(width: 130, alignment: .leading)
        } onEditingChanged: { editing in
            workspace.notchPanel.setSizeEditing(editing)
        }
    }

    private func stat(_ name: String, _ value: String, _ icon: String, _ color: Color) -> some View {
        HStack(spacing: 12) {
            OrbitIcon(name: icon, color: color)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.system(size: 11)).foregroundStyle(.secondary)
                Text(value).font(.system(size: 16, weight: .semibold)).monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 17))
        .accessibilityElement(children: .combine)
    }
}

private struct TimerControls: View {
    let activity: NotchActivity
    var inPanel = false
    @State private var customMinutes = 20
    @State private var showingPresets = false

    private var presets: some View {
        ForEach([1, 5, 10, 15, 25, 30, 45, 60], id: \.self) { minutes in
            Button(minutes == 1 ? "1 minute" : "\(minutes) minutes") {
                showingPresets = false
                activity.startTimer(minutes: minutes)
            }
        }
    }

    @ViewBuilder private var startButton: some View {
        if inPanel {
            // The nonactivating notch tracks the menu to stay open while the
            // pointer leaves the panel. Keep keyboard focus in the user's app.
            Menu("Start Timer", systemImage: "timer") { presets }
        } else {
            Button("Start Timer", systemImage: "timer") { showingPresets.toggle() }
                .buttonStyle(.glass)
                .popover(isPresented: $showingPresets) {
                    VStack(alignment: .leading, spacing: 4) { presets }
                        .buttonStyle(.accessoryBar)
                        .padding(10)
                }
        }
    }

    var body: some View {
        if activity.timerRunning {
            HStack(spacing: 8) {
                Text(activity.timerText)
                    .font(.system(size: 14, weight: .semibold, design: .monospaced))
                Button {
                    activity.stopTimer()
                } label: {
                    Image(systemName: "stop.fill")
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel("Stop timer")
            }
        } else {
            HStack(spacing: 8) {
                startButton.fixedSize()

                Stepper("\(customMinutes)m", value: $customMinutes, in: 1...120)
                    .fixedSize()
                Button("Set") {
                    activity.startTimer(minutes: customMinutes)
                }
                .buttonStyle(.glass)
            }
        }
    }
}

private struct MediaButtons: View {
    let controller: GestureController

    var body: some View {
        HStack(spacing: 5) {
            mediaButton("Previous track", "backward.fill", .previous)
            mediaButton("Play or pause", "playpause.fill", .playPause)
            mediaButton("Next track", "forward.fill", .next)
        }
        .disabled(!controller.hasAccessibility)
    }

    private func mediaButton(_ label: String, _ icon: String, _ command: MediaKeyController.Command) -> some View {
        Button {
            controller.sendMedia(command)
        } label: {
            Image(systemName: icon)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel(label)
        .help(label)
    }
}
