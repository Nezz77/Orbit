import AppKit
import Observation
import OSLog

enum HapticLevel: String, CaseIterable, Identifiable {
    case light = "Light"
    case medium = "Medium"
    case strong = "Strong"

    var id: Self { self }

    var strength: HapticStrength {
        switch self {
        case .light: .light
        case .medium: .medium
        case .strong: .strong
        }
    }
}

@MainActor @Observable
final class GestureController: @preconcurrency SlideEngineDelegate {
    private static let log = Logger(subsystem: "com.nezz77.orbit", category: "Trackpad")
    private(set) var isRunning = false
    private(set) var hasOtherOrbitInstance = false
    private(set) var hasReceivedTouch = false
    private(set) var activeSlide: EdgeAction?
    private(set) var hasAccessibility = false
    private(set) var volume = 0.0
    private(set) var brightness = 0.0
    private(set) var supportsVolume = true
    private(set) var supportsBrightness = true
    private(set) var muted = false

    var enabled = UserDefaults.standard.bool(forKey: "trackpad.enabled") {
        didSet {
            defaults.set(enabled, forKey: "trackpad.enabled")
            if started { startTrackpadIfEnabled() }
        }
    }
    var swapped = UserDefaults.standard.bool(forKey: "trackpad.swapSides") {
        didSet { defaults.set(swapped, forKey: "trackpad.swapSides") }
    }
    var haptics = UserDefaults.standard.object(forKey: "trackpad.haptics") as? Bool ?? true {
        didSet { defaults.set(haptics, forKey: "trackpad.haptics") }
    }
    var precise = UserDefaults.standard.bool(forKey: "trackpad.precise") {
        didSet { defaults.set(precise, forKey: "trackpad.precise") }
    }
    var quickMute = UserDefaults.standard.object(forKey: "trackpad.quickMute") as? Bool ?? true {
        didSet { defaults.set(quickMute, forKey: "trackpad.quickMute") }
    }
    var mediaStrip = UserDefaults.standard.bool(forKey: "trackpad.mediaStrip") {
        didSet { defaults.set(mediaStrip, forKey: "trackpad.mediaStrip") }
    }
    var bottomOnly = UserDefaults.standard.bool(forKey: "trackpad.bottomOnly") {
        didSet { defaults.set(bottomOnly, forKey: "trackpad.bottomOnly") }
    }
    var showHUD = UserDefaults.standard.object(forKey: "trackpad.showHUD") as? Bool ?? true {
        didSet {
            defaults.set(showHUD, forKey: "trackpad.showHUD")
            if !showHUD { hud.dismiss() }
        }
    }
    var freezePointer = UserDefaults.standard.bool(forKey: "trackpad.freezePointer") {
        didSet {
            defaults.set(freezePointer, forKey: "trackpad.freezePointer")
            if !freezePointer { freezer.end() }
        }
    }
    var modifier = ModifierRequirement(rawValue: UserDefaults.standard.string(forKey: "trackpad.modifier") ?? "") ?? .option {
        didSet {
            defaults.set(modifier.rawValue, forKey: "trackpad.modifier")
            if oldValue != modifier { resetGesture() }
        }
    }
    var edgeWidth: Double = min(0.30, max(0.10, UserDefaults.standard.object(forKey: "trackpad.edgeWidth") as? Double ?? 0.18)) {
        didSet { defaults.set(edgeWidth, forKey: "trackpad.edgeWidth") }
    }
    var sensitivity: Double = min(2.0, max(0.5, UserDefaults.standard.object(forKey: "trackpad.sensitivity") as? Double ?? 1.0)) {
        didSet { defaults.set(sensitivity, forKey: "trackpad.sensitivity") }
    }
    var fineControlWithModifiers: Bool = UserDefaults.standard.object(forKey: "trackpad.fineControl") as? Bool ?? true {
        didSet { defaults.set(fineControlWithModifiers, forKey: "trackpad.fineControl") }
    }
    var hapticStrength: HapticLevel = HapticLevel(rawValue: UserDefaults.standard.string(forKey: "trackpad.hapticStrength") ?? "") ?? .medium {
        didSet { defaults.set(hapticStrength.rawValue, forKey: "trackpad.hapticStrength") }
    }
    var mediaStripReverse: Bool = UserDefaults.standard.bool(forKey: "trackpad.mediaStripReverse") {
        didSet { defaults.set(mediaStripReverse, forKey: "trackpad.mediaStripReverse") }
    }
    var tapToPlay: Bool = UserDefaults.standard.bool(forKey: "trackpad.tapToPlay") {
        didSet { defaults.set(tapToPlay, forKey: "trackpad.tapToPlay") }
    }
    var flipVerticalEdges: Bool = UserDefaults.standard.bool(forKey: "trackpad.flipVerticalEdges") {
        didSet { defaults.set(flipVerticalEdges, forKey: "trackpad.flipVerticalEdges") }
    }

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let monitor = TrackpadMonitor()
    @ObservationIgnored private let engine = SlideEngine()
    @ObservationIgnored private let sound = AudioController.shared
    @ObservationIgnored private let backlight = BrightnessController.shared
    @ObservationIgnored private let hud = LevelHUD()
    @ObservationIgnored private let freezer = CursorFreezer()
    @ObservationIgnored private var windowObserver: NSObjectProtocol?
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?
    @ObservationIgnored private var instanceObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var pendingRelease: DispatchWorkItem?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var started = false
    @ObservationIgnored private var lastActive = false

    var left: EdgeAction { swapped ? .volume : .brightness }
    var right: EdgeAction { swapped ? .brightness : .volume }

    func start() {
        guard !started else { return }
        started = true
        engine.delegate = self
        engine.configuration = { [weak self] in self?.configuration() ?? EngineConfiguration() }
        // CoreAudio already refreshed its cache. Don't query the display and
        // audio devices again for every volume step during a slide.
        sound.onChange = { [weak self] in self?.syncAudioLevels() }
        sound.startObserving()
        updatePermissions()
        refreshLevels()
        startTrackpadIfEnabled()

        updateInstances()
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            let observer = NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) {
                [weak self] notification in
                guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.bundleIdentifier == Bundle.main.bundleIdentifier else { return }
                MainActor.assumeIsolated { self?.updateInstances() }
            }
            instanceObservers.append(observer)
        }

        windowObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.started else { return }
                self.updatePermissions()
                self.refreshLevels()
                if self.enabled && !self.monitor.isRunning { self.startTrackpadIfEnabled() }
            }
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                guard let self, self.started else { return }
                self.refreshLevels()
                self.startTrackpadIfEnabled()
            }
        }
    }

    func stop() {
        guard started else { return }
        started = false
        stopTrackpad()
        if let windowObserver { NotificationCenter.default.removeObserver(windowObserver) }
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        for observer in instanceObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        instanceObservers.removeAll()
        windowObserver = nil
        wakeObserver = nil
        sound.onChange = nil
        sound.stopObserving()
    }

    private func updateInstances() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        hasOtherOrbitInstance = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .contains { !$0.isTerminated && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
    }

    func updatePermissions() {
        hasAccessibility = AccessibilityPermission.isTrusted
    }

    func requestAccessibility() {
        if !AccessibilityPermission.requestIfNeeded() { AccessibilityPermission.openSystemSettings() }
        updatePermissions()
    }

    func sendMedia(_ command: MediaKeyController.Command) {
        updatePermissions()
        guard hasAccessibility else { return }
        MediaKeyController.shared.send(command)
    }

    func level(for edge: EdgeAction) -> Double {
        edge == .volume ? volume : brightness
    }

    func canAdjust(_ edge: EdgeAction) -> Bool {
        switch edge {
        case .volume: supportsVolume
        case .brightness: supportsBrightness
        }
    }

    func setLevel(_ value: Double, for edge: EdgeAction, displayHUD: Bool = false) {
        guard canAdjust(edge) else { return }
        switch edge {
        case .volume:
            sound.setLevel(value)
            volume = sound.level
            muted = sound.isMuted
        case .brightness:
            backlight.setLevel(value)
            brightness = backlight.level
        }
        if showHUD, displayHUD {
            hud.show(edge: edge, level: level(for: edge), muted: edge == .volume && muted)
        }
    }

    func refreshLevels() {
        sound.refresh()
        syncAudioLevels()
        backlight.refresh()
        brightness = backlight.level
        supportsBrightness = backlight.supportsPreciseControl || hasAccessibility
    }

    private func syncAudioLevels() {
        volume = sound.level
        muted = sound.isMuted
        supportsVolume = sound.supportsVolumeControl
    }

    func startTrackpadIfEnabled(retryDelay: TimeInterval = 1) {
        stopTrackpad()
        guard enabled else { return }
        let run = generation
        monitor.onFrame = { [weak self] frame in
            // Sample the modifier with the touch, before the main queue can fall behind.
            let keys = ModifierState.current
            DispatchQueue.main.async {
                guard let self, self.isRunning, self.generation == run else { return }
                self.consume(frame, keys: keys)
            }
        }
        isRunning = monitor.start()
        guard !isRunning else { return }
        if retryDelay == 1 { Self.log.error("Trackpad startup failed") }
        DispatchQueue.main.asyncAfter(deadline: .now() + retryDelay) { [weak self] in
            guard let self, self.generation == run, self.enabled, self.started else { return }
            self.startTrackpadIfEnabled(retryDelay: min(retryDelay * 2, 30))
        }
    }

    private func stopTrackpad() {
        generation = UUID()
        monitor.stop()
        isRunning = false
        hasReceivedTouch = false
        resetGesture()
    }

    private func resetGesture() {
        pendingRelease?.cancel()
        pendingRelease = nil
        activeSlide = nil
        lastActive = false
        engine.reset()
        freezer.end()
        hud.dismiss()
    }

    private func consume(_ frame: TouchFrame, keys: ModifierState) {
        let touchCount = frame.activeContacts.count
        if touchCount > 0 && !hasReceivedTouch {
            hasReceivedTouch = true
            Self.log.notice("Trackpad input confirmed")
        }
        if touchCount == 1 && !lastActive && !engine.isTrackingSlide { refreshLevels() }
        lastActive = touchCount > 0
        engine.process(frame, keys: keys)

        if engine.isTrackingSlide && freezePointer {
            freezer.begin()
            freezer.hold()
        } else {
            freezer.end()
        }

        pendingRelease?.cancel()
        guard engine.isTrackingSlide || lastActive else {
            pendingRelease = nil
            return
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.engine.process(TouchFrame(timestamp: frame.timestamp + 0.18, contacts: []))
            self.lastActive = false
            self.freezer.end()
        }
        pendingRelease = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
    }

    private func configuration() -> EngineConfiguration {
        var config = EngineConfiguration()
        config.leftEdge = left
        config.rightEdge = right
        config.edgeWidth = edgeWidth
        config.bottomQuarterOnly = bottomOnly
        config.sensitivity = sensitivity
        config.currentVolume = volume
        config.currentBrightness = brightness
        config.mediaStripEnabled = mediaStrip && hasAccessibility
        config.mediaStripReverse = mediaStripReverse
        config.tapToPlayEnabled = config.mediaStripEnabled && tapToPlay
        config.quickMuteEnabled = quickMute && supportsVolume
        config.requireModifier = modifier
        config.fineControlWithModifiers = fineControlWithModifiers
        config.preciseSliding = precise
        config.flipVerticalEdges = flipVerticalEdges
        return config
    }

    func slideEngine(_ engine: SlideEngine, didBeginSlide target: EdgeAction) { activeSlide = target }

    func slideEngine(_ engine: SlideEngine, didUpdateSlide target: EdgeAction, level: Double) {
        setLevel(level, for: target, displayHUD: true)
    }

    func slideEngine(_ engine: SlideEngine, didEndSlide target: EdgeAction, level: Double) { activeSlide = nil }

    func slideEngine(_ engine: SlideEngine, didTick target: EdgeAction, level: Double) {
        if haptics, canAdjust(target) { Haptics.shared.tick(hapticStrength.strength) }
    }

    func slideEngine(_ engine: SlideEngine, didRecognize command: MediaCommand) {
        switch command {
        case .mute:
            sound.toggleMute()
            muted = sound.isMuted
            if showHUD { hud.show(edge: .volume, level: volume, muted: muted) }
            if haptics { Haptics.shared.tick(.strong) }
        case .previous: sendMedia(.previous)
        case .playPause: sendMedia(.playPause)
        case .next: sendMedia(.next)
        }
    }
}
