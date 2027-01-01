import AppKit
import SwiftUI

@MainActor
final class PromptOverlayController: NSObject, NSWindowDelegate {
    let notchLayout = PromptNotchLayout()
    var targetScreen: NSScreen?
    static let floatingMinimum = CGSize(width: 460, height: 200)
    var onFloatingResize: ((CGSize) -> Void)?
    private var preferredSize = CGSize.zero
    private var applyingFrame = false
    private var window: PromptWindow?
    private var screenObservation: NSObjectProtocol?
    private var placement: PromptPlacement = .notch

    func show(placement: PromptPlacement, size: CGSize, view: some View, close: @escaping () -> Void) {
        hide()
        self.placement = placement
        preferredSize = size
        let mask: NSWindow.StyleMask = placement == .floating
            ? [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel]
            : [.borderless, .nonactivatingPanel]
        let panel = PromptWindow(contentRect: .zero, styleMask: mask, backing: .buffered, defer: false)
        panel.title = "Orbit Teleprompter"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = placement == .floating
        panel.hasShadow = placement == .floating
        panel.level = placement == .floating ? .floating : .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        if placement == .floating { panel.minSize = Self.floatingMinimum }
        if placement == .notch {
            panel.attachedToNotch = true
            panel.level = .mainMenu + 3
            panel.collectionBehavior.insert(.stationary)
            panel.isMovable = false
            panel.animationBehavior = .none
        }
        panel.closeAction = close
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        // The floating header already reserves room for the window controls.
        if placement != .fullscreen { host.safeAreaRegions = [] }
        panel.contentView = host
        window = panel
        position()
        panel.delegate = self
        if placement == .fullscreen { panel.makeKeyAndOrderFront(nil) }
        else { panel.orderFrontRegardless() }

        screenObservation = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.position(keepOrigin: true) }
        }
    }

    func hide() {
        if let screenObservation { NotificationCenter.default.removeObserver(screenObservation) }
        screenObservation = nil
        guard let window else { return }
        window.delegate = nil
        window.orderOut(nil)
        window.contentView = nil
        self.window = nil
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        window?.closeAction?()
        return false
    }

    func resize(to size: CGSize) {
        preferredSize = size
        if window != nil { position(keepOrigin: true) }
    }

    func windowDidResize(_ notification: Notification) {
        // During a drag AppKit handles reflow. Write the final size just once.
        guard window?.inLiveResize == false else { return }
        rememberResize(notification)
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        rememberResize(notification)
    }

    private func rememberResize(_ notification: Notification) {
        guard !applyingFrame, placement == .floating, let window,
              notification.object as? NSWindow === window, preferredSize != window.frame.size else { return }
        preferredSize = window.frame.size
        onFloatingResize?(preferredSize)
    }

    // Fit a smaller display without overwriting the user's preferred size.
    static func floatingFrame(size: CGSize, visible: CGRect, previous: CGRect?) -> CGRect {
        let bounds = visible.insetBy(dx: 10, dy: 10)
        let width = min(max(size.width, floatingMinimum.width), bounds.width)
        let height = min(max(size.height, floatingMinimum.height), bounds.height)
        let x = previous?.minX ?? (bounds.midX - width / 2).rounded()
        let y = previous.map { $0.maxY - height } ?? (bounds.midY - height / 2).rounded()
        return CGRect(x: min(max(x, bounds.minX), bounds.maxX - width),
                      y: min(max(y, bounds.minY), bounds.maxY - height),
                      width: width, height: height)
    }

    private func position(keepOrigin: Bool = false) {
        let available = NSScreen.screens
        let cameraScreen = placement == .notch ? NSScreen.orbitNotchedScreen : nil
        let previous = keepOrigin && placement == .floating ? window : nil
        let screen = cameraScreen ?? previous?.screen ?? targetScreen.flatMap { target in available.first { $0 == target } }
            ?? NSScreen.main ?? available.first
        guard let screen else { return }
        let visible = screen.visibleFrame
        let frame: CGRect
        switch placement {
        case .notch:
            let geometry = NotchGeometry(screen: screen)
            notchLayout.geometry = geometry
            frame = geometry.promptFrame(size: preferredSize, visibleFrame: visible)
        case .floating:
            frame = Self.floatingFrame(size: preferredSize, visible: visible, previous: previous?.frame)
        case .fullscreen:
            frame = screen.frame
        }
        guard window?.frame != frame else { return }
        applyingFrame = true
        defer { applyingFrame = false }
        window?.setFrame(frame, display: true)
    }
}

@MainActor @Observable
final class PromptNotchLayout {
    var geometry: NotchGeometry?
}

private final class PromptWindow: NSPanel {
    var attachedToNotch = false

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        // A normal window is constrained to the desktop below the menu bar.
        if attachedToNotch { return frameRect }
        return super.constrainFrameRect(frameRect, to: screen)
    }

    var closeAction: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { closeAction?() }
}

struct PromptOverlayView: View {
    let model: PrompterModel
    let notchLayout: PromptNotchLayout
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.fontResolutionContext) private var fontContext
    @State private var manualLine: Int?
    @State private var scrollingByHand = false

    private var status: String {
        if model.isFinished { return "Finished" }
        if model.mode == .manual { return "Manual" }
        if model.isPreparing { return model.preparationText }
        if model.followsVoice && model.isPlaying { return model.voiceStatus.rawValue }
        return model.isPlaying ? model.mode.title : "Paused"
    }

    var body: some View {
        Group {
            if model.placement == .notch {
                content
                    .padding(.horizontal, 28)
                    .padding(.bottom, 12)
                    .background(.black, in: NotchShape(expanded: true))
                    .ignoresSafeArea()
            } else {
                content
                    .padding(14)
                    .background(model.placement == .fullscreen ? Color.black : .clear)
                    .glassEffect(.regular, in: .rect(cornerRadius: model.placement == .fullscreen ? 0 : 22))
                    .padding(model.placement == .fullscreen ? 0 : 5)
            }
        }
        .opacity(model.overlayOpacity)
        .environment(\.colorScheme, .dark)
        .environment(\.appearsActive, true)
    }

    private var content: some View {
        VStack(spacing: 7) {
            let geometry = model.placement == .notch ? notchLayout.geometry : nil
            HStack(spacing: 0) {
                HStack(spacing: 7) {
                    if model.followsVoice && model.isPlaying {
                        Image(systemName: model.voiceStatus == .lost ? "hand.tap" : "waveform")
                            .symbolEffect(.variableColor.iterative, isActive: model.voiceStatus == .following && !reduceMotion)
                            .foregroundStyle(model.voiceStatus == .lost ? Color.orbitAmber : .orbitMint)
                            .frame(width: 20)
                    } else {
                        OrbitMark(size: 20)
                    }
                    Text(status)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Only the two shoulders occupy the menu bar. Leave the camera clear.
                if let geometry {
                    Color.clear.frame(width: geometry.cutoutWidth + 8)
                        .accessibilityHidden(true)
                }

                HStack(spacing: 7) {
                    Text(model.progress.formatted(.percent.precision(.fractionLength(0))))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .fixedSize()
                    PromptFontSizeControl(model: model)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(height: geometry?.compactSize.height ?? 25)
            .padding(.horizontal, geometry != nil && model.overlayWidth < 520 ? -12 : 0)
            .padding(.leading, model.placement == .floating ? 62 : 0)

            readingArea

            if let errorMessage = model.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(Color.orbitAmber)
                    .lineLimit(2)
            }

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        model.seek(to: model.currentWord - 8)
                    } label: {
                        Image(systemName: "backward.fill")
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("Back eight words")

                    Button {
                        model.togglePlaying()
                    } label: {
                        Image(systemName: model.isPreparing ? "xmark" : model.isPlaying ? "pause.fill" : "play.fill")
                    }
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel(model.isPreparing ? "Cancel preparation" : model.isPlaying ? "Pause" : "Play")
                    .keyboardShortcut(.space, modifiers: [])

                    Button {
                        model.seek(to: model.currentWord + 8)
                    } label: {
                        Image(systemName: "forward.fill")
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("Forward eight words")

                    Spacer(minLength: 0)
                    PromptVoiceButton(model: model)
                        .controlSize(.small)
                    PromptAutoScrollSwitch(model: model)
                        .controlSize(.small)
                    Button("Stop", systemImage: "stop.fill") { model.stop() }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .keyboardShortcut(.escape, modifiers: [])
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private struct LineLayout: Equatable {
        let font: NSFont
        let width: CGFloat
    }

    private var readingArea: some View {
        GeometryReader { proxy in
            let size = model.placement == .fullscreen ? model.fontSize * 1.65 : model.fontSize
            let scriptFont = Font.system(size: size, weight: .medium, design: model.fontFamily.design)
            let font = scriptFont.resolve(in: fontContext).ctFont as NSFont
            let layout = LineLayout(font: font, width: proxy.size.width)
            let spacing = min(10, max(3, (font.pointSize * 0.2).rounded()))
            let centered = model.readingPosition == .centered
            let anchor = centered ? proxy.size.height / 2 : 1
            let lineHeight = ceil(font.ascender - font.descender + font.leading)
            let padding = max(0, proxy.size.height - lineHeight)
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: spacing) {
                        ForEach(model.lines) { line in
                            Group {
                                if model.followsVoice {
                                    Button { model.seek(to: line.id) } label: {
                                        lineText(line).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .help("Follow from this line")
                                    .accessibilityHint("Move voice tracking to this line")
                                } else {
                                    lineText(line)
                                }
                            }
                                .id(line.id)
                                .onGeometryChange(for: Bool.self) { row in
                                    let bounds = row.frame(in: .scrollView)
                                    return bounds.minY - spacing / 2 <= anchor && bounds.maxY + spacing / 2 > anchor
                                } action: { atAnchor in
                                    guard atAnchor, scrollingByHand, model.mode == .manual else { return }
                                    guard line.id != currentLineID else { return }
                                    manualLine = line.id
                                    model.seek(to: line.id)
                                }
                        }
                    }
                    .scrollTargetLayout()
                    .font(scriptFont)
                    .padding(.top, centered ? padding / 2 : 0)
                    .padding(.bottom, centered ? padding / 2 : padding)
                }
                .task(id: layout) {
                    model.reflow(width: layout.width, font: layout.font)
                    // Let the new line IDs and heights reach the scroll view before restoring the cue.
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    scroll.scrollTo(currentLineID, anchor: model.readingPosition.anchor)
                }
                .scrollIndicators(.hidden)
                .defaultScrollAnchor(.top)
                .mask {
                    LinearGradient(
                        stops: [.init(color: centered ? .clear : .black, location: 0), .init(color: .black, location: 0.17),
                                .init(color: .black, location: 0.83), .init(color: .clear, location: 1)],
                        startPoint: .top, endPoint: .bottom
                    )
                }
                .scaleEffect(
                    x: model.mirrored ? model.mirrorAxis.scaleX : 1,
                    y: model.mirrored ? model.mirrorAxis.scaleY : 1
                )
                .onScrollPhaseChange { _, phase in
                    scrollingByHand = phase == .interacting || phase == .decelerating
                }
                .onChange(of: model.readingPosition) {
                    scroll.scrollTo(currentLineID, anchor: model.readingPosition.anchor)
                }
                .onChange(of: currentLineID) { _, next in
                    // Never snap the scroll view back while the reader is moving it.
                    if model.mode == .manual && manualLine == next {
                        manualLine = nil
                        return
                    }
                    let duration = model.followsVoice ? 0.12 : 0.32
                    withAnimation(reduceMotion || model.mode == .manual ? nil : .easeOut(duration: duration)) {
                        scroll.scrollTo(next, anchor: model.readingPosition.anchor)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: model.placement == .fullscreen ? 1180 : .infinity)
        .frame(maxWidth: .infinity)
    }

    private var currentLineID: Int {
        var lower = 0
        var upper = model.lines.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if model.lines[middle].end <= model.currentWord { lower = middle + 1 }
            else { upper = middle }
        }
        return model.lines.indices.contains(lower) ? model.lines[lower].id : 0
    }

    private func lineText(_ line: PromptLine) -> some View {
        let active = line.id <= model.currentWord && model.currentWord < line.end
        var styled = AttributedString()
        for (offset, word) in line.words.enumerated() {
            let index = line.id + offset
            var piece = AttributedString(offset == 0 ? word : " " + word)
            piece.foregroundColor = index == model.currentWord
                ? model.fontColor.highlightColor
                : .white.opacity(model.followsVoice && index < model.currentWord ? 0.36 :
                                    active ? 0.88 : model.cueBrightness.unreadOpacity)
            styled += piece
        }
        return Text(styled)
            .multilineTextAlignment(model.textAlignment.textAlignment)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: model.textAlignment.frameAlignment)
    }
}
