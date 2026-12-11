import SwiftUI

struct NotchOverlayView: View {
    let workspace: WorkspaceModel
    let presentation: NotchPresentation
    let open: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let geometry = presentation.geometry
        let expanded = presentation.isExpanded
        let size = expanded ? geometry.expandedSize : geometry.compactSize
        let shape = NotchShape(expanded: expanded)

        ZStack(alignment: .top) {
            Button(action: open) {
                compact
                    .frame(width: geometry.compactSize.width, height: geometry.compactSize.height)
                    .contentShape(NotchShape(expanded: false))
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
        .background(.black)
        .clipShape(shape)
        .contentShape(shape)
        .shadow(color: .black.opacity(expanded ? 0.55 : 0), radius: 9, y: 5)
        .animation(reduceMotion ? nil : .spring(response: expanded ? 0.42 : 0.45, dampingFraction: 1), value: expanded)
        .frame(width: geometry.windowFrame.width, height: geometry.windowFrame.height, alignment: .top)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .accessibilityIdentifier("OrbitNotch")
        .onChange(of: expanded) { _, isExpanded in
            if isExpanded { workspace.gestures.updatePermissions() }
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

    private var controls: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                OrbitMark(size: 23)
                Text("Orbit")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button {
                    workspace.navigate(.notch)
                } label: {
                    Image(systemName: "arrow.up.right")
                }
                .buttonStyle(.glass)
                .accessibilityLabel("Open Orbit")
            }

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
        .padding(.horizontal, 22)
        .padding(.top, presentation.geometry.controlTopPadding)
        .padding(.bottom, 12)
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
