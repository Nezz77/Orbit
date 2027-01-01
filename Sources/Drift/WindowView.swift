import SwiftUI

struct DriftWindowView: View {
    @ObservedObject var model: DriftModel
    @State private var dropping = false

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let stacked = width < 880
            let inset: CGFloat = width < 740 ? 16 : 32
            let detailWidth = min(430, max(304, width * 0.319))
            let previewWidth = max(1, width - 2 * inset - (stacked ? 0 : 32 + detailWidth))
            let short = geometry.size.height < 500
            let idealHeight = stacked ? previewWidth * 9 / 16 : max(335, min(previewWidth * 0.58, 680))
            let previewHeight = min(idealHeight, max(160, geometry.size.height - (short ? 90 : 150)))
            let layout = stacked ? AnyLayout(VStackLayout(spacing: 20)) : AnyLayout(HStackLayout(alignment: .top, spacing: 32))
            let compact = geometry.size.height < 760
            VStack(spacing: 0) {
                toolbar(width: width)
                Rule()
                if model.expanded {
                    DriftPreview(model: model).padding(22)
                } else {
                    ScrollView {
                        VStack(spacing: compact ? 24 : 31) {
                            layout {
                                DriftPreview(model: model)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: previewHeight)
                                Inspector(model: model)
                                    .frame(width: stacked ? nil : detailWidth, height: stacked ? nil : max(335, previewHeight))
                            }
                            LibraryView(model: model, columns: max(2, Int((width - inset * 2 + 18) / 226)))
                        }
                        .padding(.horizontal, inset)
                        .padding(.top, compact ? 20 : 26).padding(.bottom, compact ? 18 : 25)
                        if short {
                            Rule()
                            statusBar(width: width)
                        }
                    }
                    if !short {
                        Rule()
                        statusBar(width: width)
                    }
                }
            }
        }
        .background(Color.ink)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .tint(Color.lavender)
        .onAppear { model.refreshLockStatus() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshLockStatus()
        }
        .overlay {
            if dropping {
                ZStack {
                    Color.ink.opacity(0.93)
                    VStack(spacing: 18) {
                        Image(systemName: "square.and.arrow.down").font(.system(size: 43)).foregroundStyle(Color.lavender)
                        Text("Drop to import").font(.title2.bold())
                        Text("Videos and animated images").foregroundStyle(Color.soft)
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.lavender,
                         style: .init(lineWidth: 2, dash: [9, 6])).padding(16))
                .allowsHitTesting(false)
            }
        }
        .modifier(FileDrop(model: model, dropping: $dropping))
        .sheet(item: $model.sheet) { sheet in
            Group {
                if sheet == .reset {
                    ResetWallpaper(model: model)
                } else {
                    Preferences(model: model, setup: sheet == .setup)
                }
            }
            .modifier(DriftSheetLayout())
        }
        .alert("Drift", isPresented: .init(get: { model.problem != nil && model.sheet == nil },
                                           set: { if !$0 { model.problem = nil } })) {
            Button("OK") { model.problem = nil }
        } message: { Text(model.problem ?? "") }
        .alert("Remove this wallpaper?", isPresented: .init(get: { model.pendingRemoval != nil },
                                                             set: { if !$0 { model.pendingRemoval = nil } }),
               presenting: model.pendingRemoval) { item in
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) { model.remove(item) }
        } message: { item in Text("Drift will delete its copy of “\(item.name)”. Your original file will stay where it is.") }
        .background(PreviewVisibility(visible: $model.previewVisible))
    }

    private func toolbar(width: CGFloat) -> some View {
        HStack(spacing: 11) {
            DriftMark().stroke(LinearGradient(colors: [Color.lavender, Color.lilac], startPoint: .topLeading, endPoint: .bottomTrailing),
                               style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
                .frame(width: 30, height: 26)
            Text("Drift").font(.system(size: 22, weight: .bold, design: .rounded))
            Spacer()
            Button { model.requestReset() } label: {
                if width < 650 {
                    Image(systemName: "arrow.counterclockwise").frame(width: 35, height: 35)
                } else {
                    Label("Reset Wallpaper", systemImage: "arrow.counterclockwise")
                        .font(.system(size: 13, weight: .medium))
                        .padding(.horizontal, 15).frame(height: 35)
                }
            }
            .buttonStyle(SoftButton())
            .disabled(!model.canReset)
            .accessibilityLabel("Reset Wallpaper")
            .help(model.canReset ? "Restore your macOS wallpaper and keep your library" : "Already using the system wallpaper")
            Button { model.openPicker() } label: {
                HStack(spacing: 8) {
                    if let progress = model.progress {
                        ProgressView().controlSize(.small)
                        Text(progress).lineLimit(1).truncationMode(.middle).help(progress)
                    } else {
                        Image(systemName: "plus")
                        Text(width < 530 ? "Import" : "Import Wallpaper")
                    }
                }
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 15).frame(height: 35)
            }
            .buttonStyle(SoftButton()).disabled(model.progress != nil)
            .modifier(MagneticButton())
            .keyboardShortcut("o", modifiers: .command)
            .help("Import videos and animated images (⌘O)")
            Button { model.sheet = .settings } label: {
                Image(systemName: "gearshape").font(.system(size: 17, weight: .medium)).frame(width: 35, height: 35)
            }
            .buttonStyle(SoftButton())
            .help("Drift settings")
        }
        .padding(.horizontal, width < 740 ? 16 : 28)
        .frame(height: width < 740 ? 52 : 64)

    }

    private func statusBar(width: CGFloat) -> some View {
        let layout = width < 820
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 18))
        return layout {
            HStack(spacing: width < 610 ? 10 : 18) {
                ForEach([Destination.desktop, .lock], id: \.self) { destination in
                    let choice = destination == .desktop ? model.library.desktop : model.library.lock
                    let name = model.library.item(choice?.id)?.name
                    let pending = destination == .lock && model.needsLockSetup
                    Button {
                        model.selectCurrent(destination)
                        if destination == .lock && choice != nil { model.sheet = .setup }
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: destination.symbol)
                            Text(destination.rawValue)
                            if pending {
                                Label("Finish setup", systemImage: "exclamationmark.circle")
                                    .foregroundStyle(Color.orbitAmber)
                            } else {
                                Text(name ?? "System").foregroundStyle(name == nil ? Color.soft : Color.lavender)
                                    .lineLimit(1).truncationMode(.middle)
                            }
                        }.contentShape(Rectangle())
                    }
                    .help(destination == .lock ? "Lock Screen setup" : "View desktop selection")
                    if destination == .desktop {
                        if choice != nil {
                            Button { model.paused.toggle() } label: {
                                Image(systemName: model.paused ? "play.circle" : "pause.circle").font(.system(size: 16))
                            }.help(model.paused ? "Resume desktop" : "Pause desktop")
                        }
                        Rectangle().fill(Color.line).frame(width: 1, height: 16)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let message = model.notice {
                Label(message, systemImage: "checkmark.circle.fill").foregroundStyle(Color.lavender)
            } else {
                Label("Drop files anywhere to import", systemImage: "square.and.arrow.down").foregroundStyle(Color.soft)
            }
        }
        .font(.system(size: 12, weight: .medium))
        .buttonStyle(.plain)
        .foregroundStyle(.white.opacity(0.87))
        .lineLimit(1)
        .padding(.horizontal, width < 740 ? 16 : 32)
        .frame(height: width < 820 ? 61 : 45)
        .background(.white.opacity(0.017))
    }
}

private struct FileDrop: ViewModifier {
    @ObservedObject var model: DriftModel
    @Binding var dropping: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        content.dropDestination(for: URL.self) { urls, _ in
            let local = urls.filter(\.isFileURL)
            guard !local.isEmpty else { return false }
            model.importFiles(local)
            return true
        } isTargeted: { dropping = $0 }
    }
}

private struct Inspector: View {
    @ObservedObject var model: DriftModel
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(model.selection.name).font(.system(size: 29, weight: .semibold))
                    .lineLimit(1).truncationMode(.middle).help(model.selection.name)
                Spacer(minLength: 0)
                Heart(model: model, item: model.selection, size: 19)
            }
            HStack(spacing: 10) {
                Text("\(String(model.selection.width)) × \(String(model.selection.height))")
                Text("·")
                Text(model.selection.duration)
                Text("·")
                Text(model.selection.ext.uppercased())
            }.font(.system(size: 13)).foregroundStyle(Color.soft).padding(.top, 6)
            Spacer(minLength: 14)
            Rule()
            Spacer(minLength: 16)
            HStack(spacing: 8) {
                Text("Apply to").font(.system(size: 14, weight: .semibold))
                if model.target != .desktop {
                    Button { model.sheet = .setup } label: {
                        Image(systemName: "info.circle").foregroundStyle(Color.soft)
                    }.buttonStyle(.plain).help("How Lock Screen playback works")
                    Spacer()
                    Text("Via screen saver").foregroundStyle(Color.soft).font(.system(size: 12))
                }
            }
            HStack(spacing: 9) {
                ForEach(Destination.allCases, id: \.self) { target in
                    let chosen = model.target == target
                    Button { model.target = target } label: {
                        VStack(spacing: 9) {
                            Image(systemName: target.symbol).font(.system(size: 21, weight: .medium)).frame(height: 25)
                            Text(target.rawValue).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        }
                        .foregroundStyle(chosen ? Color.lavender : .white.opacity(0.85))
                        .frame(maxWidth: .infinity, minHeight: 76)
                        .background(chosen ? Color.lilac.opacity(0.14) : Color.raised,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(chosen ? Color.lilac : Color.line, lineWidth: chosen ? 1.5 : 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }.padding(.top, 12)
            Spacer(minLength: 16)
            HStack {
                Text("Scaling").font(.system(size: 14, weight: .medium))
                Spacer()
                OrbitPicker("Scaling", selection: $model.framing, showsLabel: false)
                    .controlSize(.large).frame(width: 156)
            }
            Spacer(minLength: 17)
            Button { model.apply() } label: {
                HStack(spacing: 9) {
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
                    Text("Set Wallpaper").font(.system(size: 15, weight: .semibold))
                }
                .frame(maxWidth: .infinity, minHeight: 46)
            }.buttonStyle(SoftButton(primary: true))
        }
        .padding(.vertical, 3)
    }
}

private struct DriftSheetLayout: ViewModifier {
    @Environment(\.workspaceSize) private var size

    func body(content: Content) -> some View {
        ViewThatFits(in: .vertical) {
            content.fixedSize(horizontal: false, vertical: true)
            ScrollView { content }
        }
        .frame(width: min(446, max(380, size.width - 24)))
        .frame(maxHeight: max(280, size.height - 56))
        .background(Color.ink)
        .environment(\.colorScheme, .dark)
    }
}

private struct ResetWallpaper: View {
    @ObservedObject var model: DriftModel
    @Environment(\.dismiss) private var dismiss
    @State private var changedSaver = false

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            Label("Reset Wallpaper", systemImage: "arrow.counterclockwise")
                .font(.title2.bold())
            if model.library.desktop != nil {
                Picker("Reset", selection: $model.resetTarget) {
                    ForEach(Destination.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.segmented)
            }
            if model.resetTarget != .lock {
                Text("Your original macOS wallpaper will reappear on every display. Drift keeps your imports and favorites.")
            }
            if model.resetTarget != .desktop {
                Text(ScreenSaverSetup.resetInstructions + " Then return here to clear Drift’s Lock Screen video.")
                Button { ScreenSaverSetup.openSettings() } label: {
                    Label("Open " + ScreenSaverSetup.settingsName, systemImage: "arrow.up.right")
                }
                Toggle("Orbit Drift is no longer my screen saver", isOn: $changedSaver)
                    .toggleStyle(.checkbox)
            }
            if let error = model.problem { Text(error).foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button { model.reset(model.resetTarget) } label: {
                    Text("Reset " + model.resetTarget.rawValue)
                        .font(.system(size: 14, weight: .semibold)).padding(.horizontal, 16).frame(height: 34)
                }
                .buttonStyle(SoftButton(primary: true))
                .disabled(model.resetTarget != .desktop && !changedSaver)
            }
        }
        .font(.system(size: 14)).lineSpacing(3)
        .padding(26)
    }
}

private struct Preferences: View {
    @ObservedObject var model: DriftModel
    let setup: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 19) {
            HStack {
                Text(setup ? "Lock Screen setup" : "Settings").font(.title2.bold())
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 28, height: 28) }
                    .buttonStyle(SoftButton()).keyboardShortcut(.cancelAction)
            }
            if !setup {
                Text("Use Orbit Settings to launch at login. Close the window to keep playing on all displays, or pause from the Orbit menu bar.")
                    .foregroundStyle(Color.soft)
                Rule()
                HStack {
                    Label("Desktop", systemImage: "desktopcomputer")
                    Spacer()
                    if model.library.desktop != nil {
                        Button(model.paused ? "Resume" : "Pause") { model.paused.toggle() }
                        Button("Reset Wallpaper") { model.reset(.desktop) }
                    } else { Text("System").foregroundStyle(Color.soft) }
                }
                Rule()
            }
            VStack(alignment: .leading, spacing: 10) {
                if !setup { Label("Lock Screen", systemImage: "lock") }
                if let choice = model.library.lock {
                    if let item = model.library.item(choice.id) {
                        Text(item.name).font(.headline).foregroundStyle(Color.lavender).lineLimit(2)
                    }
                    lockStatus
                    if model.needsLockSetup && model.lockStatus != .needsRepair {
                        Text(ScreenSaverSetup.instructions)
                    }
                } else {
                    Text("Choose Lock Screen or Both and click Set Wallpaper to install the Orbit Drift screen saver for your account.")
                }
                Text("The video plays while the screen saver runs. macOS can show the desktop wallpaper at the password prompt and startup.")
                    .foregroundStyle(Color.soft)
                if !setup, model.library.lock != nil {
                    Button("Reset Lock Screen…") { model.requestReset(.lock) }
                }
            }
            .lineSpacing(3)
            if !setup {
                Rule()
                HStack {
                    Label("Local library", systemImage: "folder")
                    Spacer()
                    Button("Show in Finder") {
                        do { try model.files.prepare(); NSWorkspace.shared.open(model.files.root) }
                        catch { model.problem = error.localizedDescription }
                    }
                }
            }
            if let error = model.problem { Text(error).foregroundStyle(.orange).onDisappear { model.problem = nil } }
            HStack(spacing: 10) {
                Spacer()
                if model.needsLockSetup && model.lockStatus != .needsRepair {
                    Button("Check again") { model.refreshLockStatus() }
                    openScreenSaver.keyboardShortcut(.defaultAction)
                } else {
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
                    openScreenSaver
                }
            }
        }
        .onAppear { model.refreshLockStatus() }
        .font(.system(size: 14))
        .padding(26)
    }

    private var openScreenSaver: some View {
        Button { ScreenSaverSetup.openSettings() } label: {
            Label("Open " + ScreenSaverSetup.settingsName, systemImage: "arrow.up.right")
                .font(.system(size: 14, weight: .semibold)).padding(.horizontal, 16).frame(height: 34)
        }.buttonStyle(SoftButton(primary: true))
    }

    @ViewBuilder private var lockStatus: some View {
        switch model.lockStatus {
        case .selected:
            Label("Orbit Drift is selected in macOS", systemImage: "checkmark.circle.fill")
                .foregroundStyle(Color.orbitMint)
        case .notSelected:
            Label("macOS is using another screen saver.", systemImage: "exclamationmark.circle")
                .foregroundStyle(Color.orbitAmber)
        case .mixed:
            Text("Some displays or Spaces use a different screen saver. Check each one where you want Drift.")
        case .unknown, nil:
            Text("Orbit couldn’t verify the macOS selection. Check that Orbit Drift is selected.")
        case .needsRepair:
            Text("The screen saver or its video is missing or unreadable.")
            Button("Repair Lock Screen") { model.repairLock() }
        }
    }
}

// Observe only the window containing this preview. Orbit also owns desktop and notch windows.
private struct PreviewVisibility: NSViewRepresentable {
    @Binding var visible: Bool

    final class Probe: NSView {
        var update: ((Bool) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let window else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(refresh),
                name: NSWindow.didChangeOcclusionStateNotification, object: window)
            refresh()
        }

        @objc private func refresh() {
            DispatchQueue.main.async { [weak self] in
                guard let self, let window else { return }
                update?(window.occlusionState.contains(.visible))
            }
        }
    }

    func makeNSView(context: Context) -> Probe {
        let probe = Probe()
        probe.update = { if visible != $0 { visible = $0 } }
        return probe
    }

    func updateNSView(_ nsView: Probe, context: Context) {}
}
