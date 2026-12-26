import AppKit

@MainActor
final class Desktop: NSObject {
    private(set) var windows: [NSWindow] = []
    private var url: URL?
    private var framing = Framing.fill
    private var asleep = false
    private var locked = false
    private var inactive = false
    private var saving = false
    var paused = false { didSet { updatePlayback() } }

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(rebuild),
                                              name: NSApplication.didChangeScreenParametersNotification, object: nil)
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.sessionDidResignActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(changed(_:)), name: name, object: nil)
        }
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked",
                     "com.apple.screensaver.didstart", "com.apple.screensaver.didstop"] {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(changed(_:)),
                                                                name: .init(name), object: nil)
        }
    }

    @objc private func changed(_ event: Notification) {
        switch event.name {
        case NSWorkspace.screensDidSleepNotification: asleep = true
        case NSWorkspace.screensDidWakeNotification: asleep = false
        case NSWorkspace.sessionDidResignActiveNotification: inactive = true
        case NSWorkspace.sessionDidBecomeActiveNotification: inactive = false
        case .init("com.apple.screenIsLocked"): locked = true
        case .init("com.apple.screenIsUnlocked"): locked = false
        case .init("com.apple.screensaver.didstart"): saving = true
        case .init("com.apple.screensaver.didstop"): saving = false
        default: break
        }
        updatePlayback()
    }

    private var playing: Bool { !(paused || asleep || inactive || locked || saving) }

    private func updatePlayback() {
        for window in windows {
            if let movie = window.contentView as? MovieView {
                if playing { movie.player.play() } else { movie.player.pause() }
            }
        }
    }

    func set(_ url: URL?, framing: Framing = .fill) {
        self.url = url
        self.framing = framing
        paused = false
        rebuild()
    }

    @objc private func rebuild() {
        for window in windows {
            (window.contentView as? MovieView)?.stop()
            window.orderOut(nil)
        }
        windows.removeAll()
        guard let url else { return }
        for screen in NSScreen.screens {
            let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.setFrame(screen.frame, display: false)
            window.level = .init(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
            window.ignoresMouseEvents = true
            window.isReleasedWhenClosed = false
            window.hasShadow = false
            window.hidesOnDeactivate = false
            window.canHide = false
            window.isExcludedFromWindowsMenu = true
            window.backgroundColor = .black
            window.animationBehavior = .none
            let movie = MovieView(frame: NSRect(origin: .zero, size: screen.frame.size))
            window.contentView = movie
            movie.show(url, framing: framing, playing: playing)
            windows.append(window)
            window.orderFrontRegardless()
        }
    }
}
