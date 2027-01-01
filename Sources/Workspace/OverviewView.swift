import AppKit
import SwiftUI

struct OverviewView: View {
    @Environment(\.workspaceSize) private var size
    @Bindable var workspace: WorkspaceModel
    @State private var downloadFilter: DownloadFilter = .all
    @State private var downloadSearch = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text("Orbit — Your 6-in-1 macOS Utility")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)

                GlassEffectContainer(spacing: 16) {
                    VStack(spacing: 16) {
                        if size.width >= 1060 {
                            HStack(alignment: .top, spacing: 16) {
                                teleprompterCard
                                notchCard
                                trackpadCard
                            }
                            .frame(minHeight: 255)
                            HStack(alignment: .top, spacing: 16) {
                                cleanupCard
                                downloadsCard
                            }
                            .frame(minHeight: 240)
                        } else {
                            OrbitStack(below: 740, rowSpacing: 16, alignment: .top) {
                                teleprompterCard
                                notchCard
                            }
                            OrbitStack(below: 740, rowSpacing: 16, alignment: .top) {
                                trackpadCard
                                cleanupCard
                            }
                            downloadsCard
                        }

                        DriftCard(model: workspace.drift) { workspace.selected = .drift }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, size.width < 740 ? 14 : 24)
            .padding(.top, 6)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Teleprompter Card

    private var teleprompterCard: some View {
        @Bindable var prompter = workspace.prompter

        return OrbitCard(padding: 15) {
            VStack(alignment: .leading, spacing: 12) {
                cardHeader(
                    icon: "text.alignleft",
                    color: .orbitAccent,
                    title: "Teleprompter",
                    page: .teleprompter
                ) {
                    OrbitChoiceButton(title: "Placement", selection: $prompter.placement,
                                      options: PromptPlacement.allCases, name: \.rawValue) {
                        HStack(spacing: 4) {
                            Circle().fill(Color.orbitMint).frame(width: 6, height: 6)
                            Text(prompter.placement.rawValue)
                            Image(systemName: "chevron.down").font(.system(size: 8))
                        }
                        .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .disabled(prompter.isPresenting || prompter.isPreparing)
                }

                VStack(alignment: .leading, spacing: 6) {
                    let preview = prompter.script.trimmingCharacters(in: .whitespacesAndNewlines)
                    if preview.isEmpty {
                        Text("Create. Record. Share.")
                            .font(.system(size: 15, weight: .semibold, design: prompter.fontFamily.design))
                            .foregroundStyle(Color.orbitCyan)
                        Text("Orbit brings six macOS tools together in one workspace.")
                            .font(.system(size: 14, weight: .medium, design: prompter.fontFamily.design))
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(3)
                    } else {
                        Text(preview)
                            .font(.system(size: 14, weight: .medium, design: prompter.fontFamily.design))
                            .foregroundStyle(.white.opacity(0.90))
                            .lineLimit(4)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 13))

                HStack(spacing: 8) {
                    Button {
                        if prompter.isPresenting { prompter.togglePlaying() }
                        else { prompter.start() }
                    } label: {
                        Image(systemName: prompter.isPresenting && prompter.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .disabled(prompter.wordCount == 0 && !prompter.isPresenting)

                    Button {
                        let modes = PromptMode.allCases
                        let next = ((modes.firstIndex(of: prompter.mode) ?? 0) + 1) % modes.count
                        prompter.selectMode(modes[next])
                    } label: {
                        Label(prompter.mode.title, systemImage: "waveform")
                            .font(.system(size: 10, weight: .medium))
                            .lineLimit(1)
                    }
                    .buttonStyle(.glass)
                    .disabled(prompter.isPresenting || prompter.isPreparing)

                    Spacer(minLength: 0)

                    Button("A+") { prompter.fontSize = min(48, prompter.fontSize + 2) }
                        .buttonStyle(.glass)
                        .font(.system(size: 10, weight: .semibold))
                    Button("A-") { prompter.fontSize = max(18, prompter.fontSize - 2) }
                        .buttonStyle(.glass)
                        .font(.system(size: 10, weight: .semibold))
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    // MARK: - Notch Card

    private var notchCard: some View {
        OrbitCard(padding: 15) {
            VStack(alignment: .leading, spacing: 12) {
                cardHeader(
                    icon: "macbook",
                    color: .orbitCyan,
                    title: "Notch",
                    page: .notch
                ) {
                    NotchTabMenu(workspace: workspace)
                }

                HStack(spacing: 12) {
                    HStack(spacing: 8) {
                        Button { workspace.gestures.sendMedia(.previous) } label: {
                            Image(systemName: "backward.fill")
                        }
                        Button { workspace.gestures.sendMedia(.playPause) } label: {
                            Image(systemName: "playpause.fill")
                        }
                        Button { workspace.gestures.sendMedia(.next) } label: {
                            Image(systemName: "forward.fill")
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))

                    Divider().frame(height: 24).overlay(Color.white.opacity(0.2))

                    HStack(spacing: 8) {
                        Image(systemName: "timer")
                            .foregroundStyle(Color.orbitCyan)
                        Text(workspace.activity.timerRunning ? workspace.activity.timerText : "00:00")
                            .font(.system(size: 16, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white)
                        Button {
                            if workspace.activity.timerRunning { workspace.activity.stopTimer() }
                            else { workspace.activity.startTimer(minutes: 25) }
                        } label: {
                            Image(systemName: workspace.activity.timerRunning ? "stop.fill" : "play.fill")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity)
                .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))

                Spacer(minLength: 0)

                HStack(spacing: 8) {
                    Button {
                        workspace.notchEnabled.toggle()
                    } label: {
                        Label(workspace.notchEnabled ? "On" : "Off", systemImage: "macbook")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(workspace.notchEnabled ? Color.orbitMint : .secondary)
                    }
                    .buttonStyle(.glass)

                    Label(workspace.activity.cpuText, systemImage: "cpu")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(.primary.opacity(0.06), in: Capsule())

                    Spacer(minLength: 0)

                    Label(workspace.activity.batteryText, systemImage: workspace.activity.batterySymbol)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.orbitMint)
                        .monospacedDigit()
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(.primary.opacity(0.06), in: Capsule())
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    // MARK: - Trackpad Card

    private var trackpadCard: some View {
        @Bindable var gestures = workspace.gestures

        return OrbitCard(padding: 15) {
            VStack(alignment: .leading, spacing: 12) {
                cardHeader(
                    icon: "hand.draw",
                    color: .orbitAmber,
                    title: "Trackpad",
                    page: .gestures
                ) {
                    Button {
                        gestures.swapped.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Text("Edges")
                            Image(systemName: "arrow.left.arrow.right").font(.system(size: 9))
                        }
                        .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.glass)
                }

                HStack(spacing: 14) {
                    edgeSliderColumn(gestures.left)

                    ZStack {
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [Color.orbitAccent.opacity(0.55), Color.orbitBlue.opacity(0.25), .clear],
                                    center: .center, startRadius: 4, endRadius: 54
                                )
                            )
                            .frame(width: 96, height: 96)
                        VStack(spacing: 6) {
                            GestureKeyMenu(key: $gestures.modifier, compact: true)
                            Text("Slide to adjust")
                                .font(.system(size: 10, weight: .medium))
                        }
                    }
                    .frame(maxWidth: .infinity)

                    edgeSliderColumn(gestures.right)
                }
                .padding(.vertical, 4)
                .frame(maxHeight: .infinity)

                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Button { gestures.sendMedia(.previous) } label: { Image(systemName: "backward.fill") }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                    Button { gestures.sendMedia(.playPause) } label: { Image(systemName: "playpause.fill") }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                    Button { gestures.sendMedia(.next) } label: { Image(systemName: "forward.fill") }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                    Spacer(minLength: 0)
                    Toggle("", isOn: $gestures.enabled)
                        .toggleStyle(OrbitSwitch())
                        .labelsHidden()
                        .accessibilityLabel("Enable trackpad edge gestures")
                }
                .font(.system(size: 11))
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func edgeSliderColumn(_ edge: EdgeAction) -> some View {
        let level = workspace.gestures.level(for: edge)
        let color: Color = edge == .brightness ? .orbitAmber : .orbitBlue
        return VStack(spacing: 6) {
            Image(systemName: edge.symbolName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
            GeometryReader { proxy in
                ZStack(alignment: .bottom) {
                    Capsule().fill(.primary.opacity(0.14))
                    Capsule()
                        .fill(color)
                        .frame(height: max(6, proxy.size.height * level))
                }
            }
            .frame(width: 8, height: 64)
            Text(level.formatted(.percent.precision(.fractionLength(0))))
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .frame(width: 34)
    }

    // MARK: - Cleanup Card

    private var cleanupCard: some View {
        @Bindable var cleanup = workspace.cleanup

        return OrbitCard(padding: 15) {
            VStack(alignment: .leading, spacing: 12) {
                cardHeader(
                    icon: "sparkles",
                    color: .orbitMint,
                    title: "Cleanup",
                    page: .cleanup
                ) {
                    Button(cleanup.hasScanned ? "Rescan" : "Scan") { cleanup.scan() }
                        .buttonStyle(.glass)
                        .font(.system(size: 11, weight: .medium))
                        .disabled(cleanup.scanning || cleanup.cleaning)
                }

                HStack(spacing: 18) {
                    ZStack {
                        Circle()
                            .stroke(.primary.opacity(0.12), lineWidth: 10)
                        Circle()
                            .trim(from: 0, to: cleanup.hasScanned && cleanup.scanBytes > 0 ? 0.78 : 0.15)
                            .stroke(
                                AngularGradient(
                                    colors: [.orbitMint, .orbitCyan, .orbitBlue, .orbitAmber, .orbitMint],
                                    center: .center
                                ),
                                style: StrokeStyle(lineWidth: 10, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                        VStack(spacing: 2) {
                            Text(cleanup.hasScanned ? formattedSize(cleanup.scanBytes) : "Ready")
                                .font(.system(size: 15, weight: .bold))
                                .monospacedDigit()
                            Text(cleanup.hasScanned ? "Found" : "to scan")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 104, height: 104)

                    VStack(alignment: .leading, spacing: 6) {
                        cleanupRow("App Caches", color: .orbitAmber, bytes: bytes(for: [.caches]))
                        cleanupRow("User Logs", color: .orbitBlue, bytes: bytes(for: [.logs]))
                        cleanupRow("Xcode Data", color: .orbitCyan, bytes: bytes(for: [.xcode, .xcodeArchives, .xcodeDeviceSupport]))
                        cleanupRow("iOS Backups", color: .orbitAccent, bytes: bytes(for: [.iosBackups]))
                        cleanupRow("Package Caches", color: .orbitMint, bytes: bytes(for: [.homebrew, .npm, .cocoapods, .yarn, .pip]))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: .infinity)

                HStack(spacing: 10) {
                    Button {
                        cleanup.dryRun.toggle()
                    } label: {
                        Label(cleanup.dryRun ? "Dry Run: On" : "Dry Run", systemImage: "magnifyingglass")
                            .font(.system(size: 12, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.large)

                    Button {
                        if !cleanup.hasScanned {
                            cleanup.scan()
                        } else {
                            workspace.selected = .cleanup
                        }
                    } label: {
                        Label(
                            !cleanup.hasScanned ? "Scan Storage" : "Review Items",
                            systemImage: !cleanup.hasScanned ? "magnifyingglass" : "checklist"
                        )
                        .font(.system(size: 12, weight: .semibold))
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Color.orbitBlue)
                    .controlSize(.large)
                    .disabled(cleanup.scanning || cleanup.cleaning)
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func cleanupRow(_ title: String, color: Color, bytes: Int64) -> some View {
        HStack(spacing: 7) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(workspace.cleanup.hasScanned ? formattedSize(bytes) : "—")
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
        }
    }

    private func bytes(for categories: [CleanupCategory]) -> Int64 {
        workspace.cleanup.items
            .filter { categories.contains($0.category) }
            .reduce(0) { $0 + $1.bytes }
    }

    private func formattedSize(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    // MARK: - Downloads Card

    private var downloadsCard: some View {
        @Bindable var downloads = workspace.downloads

        return OrbitCard(padding: 15) {
            VStack(alignment: .leading, spacing: 11) {
                cardHeader(
                    icon: "arrow.down.to.line",
                    color: .orbitBlue,
                    title: "Downloads",
                    page: .downloads
                ) {
                    TransferSearch(query: $downloadSearch, width: 145)
                        .font(.system(size: 11))
                }

                OrbitWrap(spacing: 6, rowSpacing: 6) {
                    ForEach(DownloadFilter.allCases) { filter in
                        let count = downloads.items.filter { filter.includes($0.phase) }.count
                        Button {
                            downloadFilter = filter
                        } label: {
                            Text("\(filter.rawValue) (\(count))")
                                .font(.system(size: 10, weight: downloadFilter == filter ? .semibold : .medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    downloadFilter == filter ? Color.orbitBlue.opacity(0.85) : Color.primary.opacity(0.08),
                                    in: Capsule()
                                )
                                .foregroundStyle(downloadFilter == filter ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }

                    OrbitPicker("Concurrent", selection: $downloads.maxConcurrent, options: Array(1...5),
                                showsLabel: false) { "Concurrent: \($0)" }
                    .fixedSize()
                    .font(.system(size: 10))
                }

                let query = downloadSearch.trimmingCharacters(in: .whitespacesAndNewlines)
                let visible = downloads.items.filter { item in
                    downloadFilter.includes(item.phase) &&
                    (query.isEmpty || item.name.localizedCaseInsensitiveContains(query))
                }

                if visible.isEmpty {
                    VStack(spacing: 6) {
                        Text(downloads.items.isEmpty ? "No downloads queued yet." : "No matching downloads.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Button("Add Download Link") { workspace.selected = .downloads }
                            .buttonStyle(.glass)
                            .font(.system(size: 11))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: 8) {
                        ForEach(visible.prefix(3)) { item in
                            HStack(spacing: 10) {
                                OrbitIcon(name: "doc.fill", color: .orbitBlue, size: 28)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.name)
                                        .font(.system(size: 11, weight: .semibold))
                                        .lineLimit(1)
                                    ProgressView(value: item.phase == .completed ? 1.0 : (item.fraction ?? 0))
                                        .tint(item.phase == .completed ? .orbitMint : (item.phase == .paused ? .secondary : .orbitBlue))
                                }
                                Spacer(minLength: 6)
                                Text(item.phase.rawValue)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                                if item.phase == .downloading || item.phase == .queued {
                                    Button { downloads.pause(item.id) } label: {
                                        Image(systemName: "pause.fill")
                                    }
                                    .buttonStyle(.plain)
                                } else if item.phase == .paused || item.phase == .failed {
                                    Button { downloads.resume(item.id) } label: {
                                        Image(systemName: "play.fill")
                                    }
                                    .buttonStyle(.plain)
                                } else if item.phase == .completed, let saved = item.savedFile {
                                    Button { NSWorkspace.shared.activateFileViewerSelecting([saved]) } label: {
                                        Image(systemName: "folder")
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    // MARK: - Shared Card Header

    private func cardHeader<Trailing: View>(
        icon: String,
        color: Color,
        title: String,
        page: WorkspacePage,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: 8) {
            OrbitIcon(name: icon, color: color, size: 28)
            Text(title)
                .font(.system(size: 14, weight: .semibold))
            Spacer(minLength: 4)
            trailing()
            Button {
                workspace.selected = page
            } label: {
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(5)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel("Open \(title)")
        }
    }
}

// Let macOS anchor the menu to the invoking button and flip it near screen edges.
private struct NotchTabMenu: View {
    let workspace: WorkspaceModel
    @State private var presented = false

    var body: some View {
        Button { presented.toggle() } label: {
            HStack(spacing: 4) {
                Text(workspace.availableNotchTabs.contains(workspace.notchTab) ? workspace.notchTab.rawValue : "Home")
                Image(systemName: "chevron.down")
                    .rotationEffect(.degrees(presented ? 180 : 0))
            }
            .font(.system(size: 11, weight: .medium))
        }
        .buttonStyle(.glass)
        .accessibilityLabel("Choose notch tab")
        .popover(isPresented: $presented, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(workspace.availableNotchTabs) { tab in
                    Button {
                        workspace.notchTab = tab
                        presented = false
                    } label: {
                        HStack {
                            Image(systemName: tab.icon).frame(width: 18)
                            Text(tab.rawValue)
                            Spacer()
                            if workspace.notchTab == tab { Image(systemName: "checkmark") }
                        }
                        .padding(6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.accessoryBar)
                }
            }
            .frame(width: 158)
            .padding(8)
        }
    }
}
