import AppKit

// Exercise AppKit's buttons without switching the test machine's active Space.
private final class TestWindow: NSWindow {
    var exits = 0
    var minimizes = 0
    override func toggleFullScreen(_ sender: Any?) { exits += 1 }
    override func performMiniaturize(_ sender: Any?) { minimizes += 1 }
    override var isVisible: Bool { true }
}

@main @MainActor
struct WindowControlTests {
    static func waitForMainQueue() {
        var drained = false
        DispatchQueue.main.async { drained = true }
        let deadline = Date().addingTimeInterval(1)
        while !drained && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        precondition(drained)
    }

    static func main() {
        NSApplication.shared.setActivationPolicy(.accessory)
        let window = TestWindow(contentRect: NSRect(x: 0, y: 0, width: 940, height: 630),
                                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                backing: .buffered, defer: false)
        let yellow = window.standardWindowButton(.miniaturizeButton)!
        let green = window.standardWindowButton(.zoomButton)!
        let originalAction = yellow.action
        let originalTarget = yellow.target
        let greenAction = green.action
        let greenTarget = green.target
        let frame = window.frame
        let controls = WorkspaceWindowControls()
        window.contentView!.addSubview(controls)

        func post(_ name: Notification.Name) {
            NotificationCenter.default.post(name: name, object: window)
        }
        func minimizeButtons() -> [NSButton] {
            yellow.superview!.subviews.compactMap { $0 as? NSButton }.filter { $0.target === controls }
        }
        func enter() {
            yellow.isEnabled = false
            green.isEnabled = false
            post(NSWindow.didEnterFullScreenNotification)
            precondition(green.isEnabled && yellow.isHidden && !yellow.isEnabled)
            precondition(green.action == greenAction && green.target === greenTarget)
            precondition(minimizeButtons().count == 1 && minimizeButtons()[0].isEnabled)
        }
        func checkRestored() {
            precondition(!yellow.isHidden && minimizeButtons().isEmpty)
            precondition(yellow.target === originalTarget && yellow.action == originalAction)
            precondition(window.frame == frame)
        }
        checkRestored()
        enter()
        post(NSWindow.willExitFullScreenNotification)
        post(NSWindow.didExitFullScreenNotification)
        waitForMainQueue()
        checkRestored()
        precondition(window.minimizes == 0)

        enter()
        post(NSWindow.didBecomeKeyNotification)
        precondition(minimizeButtons().count == 1)
        minimizeButtons()[0].performClick(nil)
        precondition(window.exits == 1 && window.minimizes == 0)
        NotificationCenter.default.post(name: NSWindow.didExitFullScreenNotification, object: NSWindow())
        precondition(minimizeButtons().count == 1 && window.minimizes == 0)
        post(NSWindow.willExitFullScreenNotification)
        checkRestored()
        precondition(window.minimizes == 0)
        post(NSWindow.didExitFullScreenNotification)
        waitForMainQueue()
        precondition(window.minimizes == 1)

        enter()
        minimizeButtons()[0].performClick(nil)
        controls.removeFromSuperview()
        post(NSWindow.didExitFullScreenNotification)
        waitForMainQueue()
        checkRestored()
        precondition(window.exits == 2 && window.minimizes == 1)
        print("Workspace buttons, exit before minimize, window isolation and teardown passed")
    }
}
