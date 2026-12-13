import SwiftUI
import UniformTypeIdentifiers

struct NotchOverlayView: View {
    let workspace: WorkspaceModel
    let presentation: NotchPresentation
    let open: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dropTargeted = false

    var body: some View {
        let geometry = presentation.geometry
        let expanded = presentation.isExpanded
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
            if !workspace.notchUseLiquidGlass {
                shape.fill(.black)
            }
        }
        .glassEffect(workspace.notchUseLiquidGlass ? .regular : .identity, in: shape)
        .clipShape(shape)
        .contentShape(shape)
        .shadow(color: .black.opacity(expanded ? 0.55 : (isPill ? 0.35 : 0)), radius: 9, y: 5)
        .padding(.top, isPill ? 6 : 0)
        .animation(reduceMotion ? nil : .spring(response: expanded ? 0.42 : 0.45, dampingFraction: 1), value: expanded)
        .frame(width: geometry.windowFrame.width, height: geometry.windowFrame.height, alignment: .top)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .accessibilityIdentifier("OrbitNotch")
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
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
        .onChange(of: expanded) { _, isExpanded in
            if isExpanded { workspace.gestures.updatePermissions() }
            if workspace.notchHaptics { Haptics.shared.tick(.light) }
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
        .padding(.horizontal, 12)
        .accessibilityElement(children: .combine)
    }

    private var availableTabs: [NotchTab] {
        NotchTab.allCases.filter { tab in
            switch tab {
            case .home: true
            case .shelf: workspace.notchEnableShelf
            case .timer: workspace.notchEnableTimerTab
            case .clipboard: workspace.notchEnableClipboardTab
            case .notes: workspace.notchEnableNotes
            case .stats: workspace.notchEnableStats
            case .colorPicker: workspace.notchEnableColorPicker
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                OrbitMark(size: 22)
                Text("Orbit")
                    .font(.system(size: 13, weight: .semibold))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(availableTabs) { tab in
                            Button {
                                workspace.notchTab = tab
                            } label: {
                                Label(tab.rawValue, systemImage: tab.icon)
                                    .font(.system(size: 11, weight: .medium))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(
                                        workspace.notchTab == tab ? Color.white.opacity(0.18) : Color.clear,
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Button {
                    workspace.navigate(.notch)
                } label: {
                    Image(systemName: "arrow.up.right")
                }
                .buttonStyle(.glass)
                .accessibilityLabel("Open Orbit")
            }

            tabContent
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, 22)
        .padding(.top, presentation.geometry.controlTopPadding)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private var tabContent: some View {
        switch workspace.notchTab {
        case .home:
            homeTab
        case .shelf:
            shelfTab
        case .timer:
            VStack(alignment: .leading, spacing: 8) {
                TimerControls(activity: workspace.activity)
                Toggle("Play chime when timer finishes", isOn: Binding(
                    get: { workspace.activity.timerSoundEnabled },
                    set: { workspace.activity.timerSoundEnabled = $0 }
                ))
                .toggleStyle(.switch)
                .font(.system(size: 11))
            }
        case .clipboard:
            clipboardTab
        case .notes:
            TextEditor(text: Binding(
                get: { workspace.activity.quickNote },
                set: { workspace.activity.quickNote = $0 }
            ))
            .font(.system(size: 12))
            .scrollContentBackground(.hidden)
            .padding(6)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
        case .stats:
            HStack(spacing: 16) {
                Label(workspace.activity.batteryText, systemImage: workspace.activity.batterySymbol)
                    .foregroundStyle(Color.orbitMint)
                Label("CPU \(workspace.activity.cpuText)", systemImage: "cpu")
                    .foregroundStyle(Color.orbitAccent)
                Label("Mem \(workspace.activity.memoryText)", systemImage: "memorychip")
                    .foregroundStyle(Color.orbitBlue)
                Label(workspace.activity.storageText, systemImage: "internaldrive")
                    .foregroundStyle(Color.orbitCyan)
            }
            .font(.system(size: 12, weight: .medium))
            .monospacedDigit()
        case .colorPicker:
            HStack(spacing: 12) {
                Button("Pick Screen Color", systemImage: "eyedropper") {
                    workspace.activity.pickScreenColor()
                }
                .buttonStyle(.glass)
                if let hex = workspace.activity.pickedColorHex {
                    Text("\(hex) (copied)")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                }
            }
        }
    }

    private var homeTab: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Label(workspace.activity.batteryText, systemImage: workspace.activity.batterySymbol)
                    .foregroundStyle(Color.orbitMint)
                Spacer(minLength: 0)
                if workspace.notchShowCPU {
                    Label(workspace.activity.cpuText, systemImage: "cpu")
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                if workspace.downloads.activeCount > 0 {
                    Button {
                        workspace.navigate(.downloads)
                    } label: {
                        Label(workspace.downloads.activeCount.formatted(), systemImage: "arrow.down.circle")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.orbitBlue)
                    .accessibilityLabel("Open active downloads")
                } else {
                    Text(workspace.activity.storageText).foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 11, weight: .medium))
            .monospacedDigit()

            if let activeDownload = workspace.downloads.currentTransfer {
                if let progress = activeDownload.fraction {
                    ProgressView(value: progress)
                        .accessibilityLabel(activeDownload.name)
                } else {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel(activeDownload.name)
                }
            }

            if workspace.notchShowMedia {
                Divider()
                HStack(spacing: 7) {
                    MediaButtons(controller: workspace.gestures)
                    Spacer(minLength: 0)
                    TimerControls(activity: workspace.activity)
                }
                if !workspace.gestures.hasAccessibility {
                    Button("Allow media controls") { workspace.gestures.requestAccessibility() }
                        .buttonStyle(.link)
                        .font(.system(size: 11))
                }
            } else {
                Divider()
                HStack(spacing: 7) {
                    Spacer(minLength: 0)
                    TimerControls(activity: workspace.activity)
                }
            }
        }
    }

    private var shelfTab: some View {
        VStack(alignment: .leading, spacing: 6) {
            if workspace.activity.shelfItems.isEmpty {
                Text("Drop files onto the notch to keep them handy.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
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
                                .buttonStyle(.glass)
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
                }
            }
        }
    }

    private var clipboardTab: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !workspace.activity.capturesClipboard {
                Button("Enable Clipboard History") {
                    workspace.activity.capturesClipboard = true
                }
                .buttonStyle(.glass)
            } else if workspace.activity.clips.isEmpty {
                Text("Copied text will appear here.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(workspace.activity.clips.prefix(6)) { clip in
                            Button {
                                workspace.activity.copy(clip)
                            } label: {
                                Text(clip.text.replacingOccurrences(of: "\n", with: " "))
                                    .font(.system(size: 11))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}

struct NotchSettingsView: View {
    @Bindable var workspace: WorkspaceModel

    var body: some View {
        @Bindable var activity = workspace.activity

        WorkspaceScroll {
            WorkspaceHeader(title: "Notch", subtitle: "Keep your system status and quick controls beside the camera.") {
                Toggle("Show notch", isOn: $workspace.notchEnabled)
                    .toggleStyle(.switch)
            }

            OrbitCard {
                VStack(alignment: .leading, spacing: 12) {
                    OrbitSectionTitle(title: "Shape & Appearance")
                    Picker("Shape style", selection: $workspace.notchShapeStyle) {
                        ForEach(NotchShapeStyle.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    HStack(spacing: 18) {
                        Toggle("Liquid Glass surface", isOn: $workspace.notchUseLiquidGlass)
                        Toggle("Minimalistic mode", isOn: $workspace.notchMinimalistic)
                        Toggle("Haptic feedback", isOn: $workspace.notchHaptics)
                    }
                    .toggleStyle(.switch)

                    HStack(spacing: 20) {
                        Slider(value: $workspace.notchWidth, in: 460...800, step: 10) {
                            Text("Width \(Int(workspace.notchWidth)) pt")
                                .monospacedDigit()
                                .frame(width: 92, alignment: .leading)
                        }
                        Slider(value: $workspace.notchHeight, in: 160...280, step: 10) {
                            Text("Height \(Int(workspace.notchHeight)) pt")
                                .monospacedDigit()
                                .frame(width: 92, alignment: .leading)
                        }
                    }

                    HStack(spacing: 20) {
                        Slider(value: $workspace.notchTopRadius, in: 4...36, step: 1) {
                            Text("Top radius \(Int(workspace.notchTopRadius))")
                                .monospacedDigit()
                                .frame(width: 92, alignment: .leading)
                        }
                        Slider(value: $workspace.notchBottomRadius, in: 8...40, step: 1) {
                            Text("Bottom radius \(Int(workspace.notchBottomRadius))")
                                .monospacedDigit()
                                .frame(width: 92, alignment: .leading)
                        }
                    }
                }
            }

            OrbitCard {
                VStack(alignment: .leading, spacing: 12) {
                    OrbitSectionTitle(title: "Notch Tabs")
                    HStack(spacing: 18) {
                        Toggle("Shelf", isOn: $workspace.notchEnableShelf)
                        Toggle("Timer", isOn: $workspace.notchEnableTimerTab)
                        Toggle("Clipboard", isOn: $workspace.notchEnableClipboardTab)
                        Toggle("Notes", isOn: $workspace.notchEnableNotes)
                        Toggle("Stats", isOn: $workspace.notchEnableStats)
                        Toggle("Color Picker", isOn: $workspace.notchEnableColorPicker)
                    }
                    .toggleStyle(.switch)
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
                    HStack(spacing: 18) {
                        Toggle("Show timer in notch", isOn: $workspace.notchShowTimer)
                        Toggle("Show battery in notch", isOn: $workspace.notchShowBattery)
                        Toggle("Show active downloads", isOn: $workspace.notchShowDownloads)
                    }
                    .toggleStyle(.switch)
                    HStack(spacing: 18) {
                        Toggle("Show CPU in expanded notch", isOn: $workspace.notchShowCPU)
                        Toggle("Show media controls in notch", isOn: $workspace.notchShowMedia)
                    }
                    .toggleStyle(.switch)
                }
            }

            GlassEffectContainer(spacing: 14) {
                HStack(spacing: 14) {
                    stat("Battery", workspace.activity.batteryText, workspace.activity.batterySymbol, .orbitMint)
                    stat("CPU", workspace.activity.cpuText, "cpu", .orbitAccent)
                    stat("Memory", workspace.activity.memoryText, "memorychip", .orbitBlue)
                    stat("Free storage", workspace.activity.storageText, "internaldrive", .orbitCyan)
                }
            }

            HStack(alignment: .top, spacing: 14) {
                OrbitCard {
                    VStack(alignment: .leading, spacing: 13) {
                        OrbitSectionTitle(title: "Timer")
                        TimerControls(activity: workspace.activity)
                        Toggle("Play chime when timer finishes", isOn: $activity.timerSoundEnabled)
                            .toggleStyle(.switch)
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
                    HStack {
                        OrbitSectionTitle(title: "Clipboard history")
                        Spacer()
                        Picker("Max items", selection: $activity.clipboardLimit) {
                            ForEach([10, 15, 25, 50], id: \.self) { count in
                                Text("\(count) items").tag(count)
                            }
                        }
                        .fixedSize()
                        Toggle("Remember copied text", isOn: $activity.capturesClipboard)
                            .toggleStyle(.switch)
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
    @State private var customMinutes = 20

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
                .accessibilityLabel("Stop timer")
            }
        } else {
            HStack(spacing: 8) {
                Menu {
                    ForEach([1, 5, 10, 15, 25, 30, 45, 60], id: \.self) { minutes in
                        Button(minutes == 1 ? "1 minute" : "\(minutes) minutes") {
                            activity.startTimer(minutes: minutes)
                        }
                    }
                } label: {
                    Label("Start Timer", systemImage: "timer")
                }
                .fixedSize()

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
        .accessibilityLabel(label)
        .help(label)
    }
}
