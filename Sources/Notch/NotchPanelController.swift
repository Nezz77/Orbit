import AppKit
import Observation
import SwiftUI

extension NSScreen {
    static var orbitNotchedScreen: NSScreen? {
        screens.first { $0.safeAreaInsets.top > 0 }
    }
}

extension NotchGeometry {
    @MainActor
    init(screen: NSScreen, expandedWidth: CGFloat = 640, expandedHeight: CGFloat = 200) {
        self.init(
            displayFrame: screen.frame, safeTop: screen.safeAreaInsets.top,
            leftAreaWidth: screen.auxiliaryTopLeftArea?.width,
            rightAreaWidth: screen.auxiliaryTopRightArea?.width,
            expandedWidth: expandedWidth, expandedHeight: expandedHeight
        )
    }
}

@MainActor @Observable
final class NotchPresentation {
    var geometry: NotchGeometry
    var isExpanded = false
    var isPreviewingSize = false
    var isEditingNote = false
    var showsControls: Bool { isExpanded || isPreviewingSize }

    init(geometry: NotchGeometry) {
        self.geometry = geometry
    }
}

@MainActor
final class NotchPanelController {
    var root: ((NotchPresentation) -> AnyView)?
    var isEnabled = false {
        didSet {
            guard oldValue != isEnabled else { return }
            if isEnabled { show() }
            else { hide() }
        }
    }

    private var panel: NotchPanel?
    private var presentation: NotchPresentation?
    private var screensObserver: NSObjectProtocol?
    private var pointerMonitors: [Any] = []
    private var menuObservers: [NSObjectProtocol] = []
    private var trackingMenu: NSMenu?
    private var hoverTask: Task<Void, Never>?
    private var previewTask: Task<Void, Never>?
    private var isEditingSize = false
    private var isHovering = false
    private var opensOnHover = true
    private var hoverDelay = 0.12
    private var expandedWidth: CGFloat = 640
    private var expandedHeight: CGFloat = 200

    func configure(
        opensOnHover: Bool,
        hoverDelay: Double,
        expandedWidth: Double,
        expandedHeight: Double
    ) {
        let sizeChanged = self.expandedWidth != expandedWidth || self.expandedHeight != expandedHeight
        let interactionChanged = self.opensOnHover != opensOnHover || self.hoverDelay != hoverDelay
        guard sizeChanged || interactionChanged else { return }
        self.opensOnHover = opensOnHover
        self.hoverDelay = hoverDelay
        self.expandedWidth = expandedWidth
        self.expandedHeight = expandedHeight
        cancelHover()
        if sizeChanged && isEnabled {
            previewSize()
            position()
        } else {
            updatePointer()
        }
    }

    func setSizeEditing(_ editing: Bool) {
        guard presentation != nil else { return }
        isEditingSize = editing
        previewSize()
    }

    func previewSize() {
        guard let presentation else { return }
        if !presentation.isPreviewingSize {
            endNoteEditing()
            cancelHover()
            presentation.isPreviewingSize = true
            panel?.ignoresMouseEvents = true
        }
        previewTask?.cancel()
        previewTask = nil
        // Hold through pauses in a drag. Keyboard changes and mouse-up get a short preview.
        guard !isEditingSize else { return }
        previewTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            self?.endSizePreview()
        }
    }

    func endSizePreview() {
        previewTask?.cancel()
        previewTask = nil
        isEditingSize = false
        guard let presentation, presentation.isPreviewingSize else { return }
        presentation.isPreviewingSize = false
        updatePointer()
    }

    func open() {
        guard let presentation, !presentation.isExpanded else { return }
        cancelHover()
        presentation.isExpanded = true
        updatePointer()
    }

    func beginNoteEditing() {
        guard let panel, let presentation, presentation.isExpanded,
              !presentation.isPreviewingSize, !presentation.isEditingNote else { return }
        cancelHover()
        presentation.isEditingNote = true
        panel.acceptsNoteInput = true
        panel.makeKey()
    }

    func endNoteEditing() {
        guard let panel, let presentation, presentation.isEditingNote else { return }
        presentation.isEditingNote = false
        panel.makeFirstResponder(nil)
        panel.acceptsNoteInput = false
        if panel.isKeyWindow {
            // Give keyboard focus back to the previous app without activating Orbit.
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
        updatePointer()
    }

    private func show() {
        screensObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.position() }
        }
        position()
    }

    private func hide() {
        if let screensObserver { NotificationCenter.default.removeObserver(screensObserver) }
        screensObserver = nil
        dismissPanel()
    }

    private func dismissPanel() {
        endSizePreview()
        panel?.onEndNoteEditing = nil
        presentation?.isEditingNote = false
        cancelHover()
        for monitor in pointerMonitors { NSEvent.removeMonitor(monitor) }
        pointerMonitors.removeAll()
        for observer in menuObservers { NotificationCenter.default.removeObserver(observer) }
        menuObservers.removeAll()
        trackingMenu = nil
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
        presentation = nil
    }

    private func cancelHover() {
        hoverTask?.cancel()
        hoverTask = nil
        isHovering = false
    }

    private func position() {
        guard let screen = NSScreen.orbitNotchedScreen ?? NSScreen.main else {
            dismissPanel()
            return
        }
        let geometry = NotchGeometry(screen: screen, expandedWidth: expandedWidth, expandedHeight: expandedHeight)

        if let panel, let presentation {
            if presentation.geometry != geometry {
                cancelHover()
                presentation.geometry = geometry
                panel.setFrame(geometry.windowFrame, display: true, animate: false)
            }
        } else if let root {
            let presentation = NotchPresentation(geometry: geometry)
            let window = NotchPanel(frame: geometry.windowFrame)
            window.onEndNoteEditing = { [weak self] in self?.endNoteEditing() }
            let host = NotchHostingView(rootView: root(presentation))
            host.sizingOptions = []
            host.safeAreaRegions = []
            window.contentView = host
            self.presentation = presentation
            panel = window
            installPointerMonitors()
            observeMenus()
            window.orderFrontRegardless()
        }
        updatePointer()
    }

    private func installPointerMonitors() {
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.updatePointer() }
        }) {
            pointerMonitors.append(monitor)
        }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.updatePointer() }
            return event
        }) {
            pointerMonitors.append(monitor)
        }
    }

    private func observeMenus() {
        let center = NotificationCenter.default
        menuObservers = [
            center.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self, let menu = event.object as? NSMenu, self.trackingMenu == nil,
                          let presentation = self.presentation, presentation.isExpanded,
                          presentation.geometry.surfaceFrame(expanded: true).contains(NSEvent.mouseLocation)
                    else { return }
                    self.trackingMenu = menu
                    self.cancelHover()
                }
            },
            center.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self, let menu = event.object as? NSMenu, self.trackingMenu === menu else { return }
                    self.trackingMenu = nil
                    self.updatePointer()
                }
            }
        ]
    }

    private func updatePointer() {
        guard let panel, let presentation, !presentation.isPreviewingSize else { return }
        let point = NSEvent.mouseLocation
        let geometry = presentation.geometry
        let expanded = presentation.isExpanded

        // The panel stays at full size while SwiftUI animates its surface.
        // Keep the transparent area from intercepting events in other apps.
        let surface = geometry.surfaceFrame(expanded: expanded)
        let localPoint = CGPoint(x: point.x - surface.minX, y: surface.maxY - point.y)
        let ignoresMouse = !surface.contains(point)
            || !NotchShape(expanded: expanded).path(in: CGRect(origin: .zero, size: surface.size)).contains(localPoint)
        if panel.ignoresMouseEvents != ignoresMouse { panel.ignoresMouseEvents = ignoresMouse }
        guard !presentation.isEditingNote, trackingMenu == nil, expanded || opensOnHover else { return }

        let hovering = geometry.hoverFrame(expanded: expanded).contains(point)
        guard hoverTask == nil || hovering != isHovering else { return }
        isHovering = hovering
        hoverTask?.cancel()
        hoverTask = nil
        guard hovering != expanded else { return }

        let delay = hovering ? hoverDelay : 0.15
        hoverTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, self.presentation === presentation else { return }
            self.hoverTask = nil
            let stillHovering = geometry.hoverFrame(expanded: expanded).contains(NSEvent.mouseLocation)
            if stillHovering == hovering { presentation.isExpanded = hovering }
            self.updatePointer()
        }
    }
}
