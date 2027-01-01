import AppKit
import SwiftUI

extension View {
    func workspaceWindowControls() -> some View {
        // Automatic full-screen eligibility can change when Orbit hides its Dock icon.
        windowFullScreenBehavior(.enabled)
            .windowResizeBehavior(.enabled)
            .windowMinimizeBehavior(.enabled)
            .windowToolbarFullScreenVisibility(.visible)
            .background { WorkspaceWindowReader().frame(width: 0, height: 0) }
    }
}

private struct WorkspaceWindowReader: NSViewRepresentable {
    func makeNSView(context: Context) -> WorkspaceWindowControls { WorkspaceWindowControls() }
    func updateNSView(_ view: WorkspaceWindowControls, context: Context) {}
}

// Observe only the window hosting the workspace. SwiftUI owns its NSWindowDelegate.
final class WorkspaceWindowControls: NSView {
    private weak var observedWindow: NSWindow?
    private weak var systemMinimizeButton: NSButton?
    private var fullScreenMinimizeButton: NSButton?
    private var minimizeAfterExit = false
    private var inFullScreen = false
    private static let events = [
        NSWindow.didEnterFullScreenNotification, NSWindow.didBecomeKeyNotification,
        NSWindow.didEndSheetNotification, NSWindow.willExitFullScreenNotification,
        NSWindow.didExitFullScreenNotification, NSWindow.willCloseNotification
    ]

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window !== observedWindow else { return }
        if let observedWindow {
            for name in Self.events {
                NotificationCenter.default.removeObserver(self, name: name, object: observedWindow)
            }
            reset()
        }
        observedWindow = window
        guard let window else { return }
        for name in Self.events {
            NotificationCenter.default.addObserver(self, selector: #selector(handle(_:)), name: name, object: window)
        }
        if window.styleMask.contains(.fullScreen) { entered() }
    }

    @objc private func handle(_ event: Notification) {
        switch event.name {
        case NSWindow.didEnterFullScreenNotification: entered()
        case NSWindow.willExitFullScreenNotification: leaving()
        case NSWindow.didExitFullScreenNotification: exited()
        case NSWindow.willCloseNotification: reset()
        default: refresh()
        }
    }

    private func entered() {
        inFullScreen = true
        minimizeAfterExit = false
        refresh()
    }

    private func refresh() {
        guard inFullScreen, let window, window.attachedSheet == nil else { return }
        // Keep the native green button's action, including macOS tiling and zoom.
        window.standardWindowButton(.zoomButton)?.isEnabled = true
        // AppKit keeps the window's own minimize button disabled in a full-screen
        // Space. Use its standard button factory for an exit-then-minimize action.
        guard let original = window.standardWindowButton(.miniaturizeButton),
              let titleBar = original.superview, original !== systemMinimizeButton else { return }
        restoreMinimizeButton()
        guard !original.isHidden, let button = NSWindow.standardWindowButton(
            .miniaturizeButton, for: [.titled, .closable, .miniaturizable, .resizable]
        ) else { return }
        systemMinimizeButton = original
        fullScreenMinimizeButton = button
        button.target = self
        button.action = #selector(requestMinimize)
        button.setAccessibilityLabel("Exit Full Screen and Minimize")
        button.toolTip = "Exit Full Screen and Minimize"
        button.frame = original.frame
        button.translatesAutoresizingMaskIntoConstraints = false
        titleBar.addSubview(button, positioned: .above, relativeTo: original)
        NSLayoutConstraint.activate([
            button.centerXAnchor.constraint(equalTo: original.centerXAnchor),
            button.centerYAnchor.constraint(equalTo: original.centerYAnchor),
            button.widthAnchor.constraint(equalTo: original.widthAnchor),
            button.heightAnchor.constraint(equalTo: original.heightAnchor)
        ])
        original.isHidden = true
    }

    @objc private func requestMinimize() {
        guard inFullScreen, let window, window.attachedSheet == nil else { return }
        // A full-screen Space cannot be minimized. Let AppKit restore the frame first.
        minimizeAfterExit = true
        window.toggleFullScreen(nil)
    }

    private func leaving() {
        inFullScreen = false
        restoreMinimizeButton()
    }

    private func restoreMinimizeButton() {
        fullScreenMinimizeButton?.removeFromSuperview()
        fullScreenMinimizeButton = nil
        systemMinimizeButton?.isHidden = false
        systemMinimizeButton = nil
    }

    private func exited() {
        leaving()
        guard minimizeAfterExit, let window else { return }
        minimizeAfterExit = false
        DispatchQueue.main.async { [weak self, weak window] in
            guard let window, self?.window === window, window.isVisible,
                  !window.styleMask.contains(.fullScreen), window.attachedSheet == nil else { return }
            window.performMiniaturize(nil)
        }
    }

    private func reset() {
        minimizeAfterExit = false
        leaving()
    }
}
