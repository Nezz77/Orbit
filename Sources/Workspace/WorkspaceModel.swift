import AppKit
import Observation
import ServiceManagement
import SwiftUI

enum WorkspacePage: String, CaseIterable, Identifiable {
    case overview, teleprompter, notch, gestures, cleanup, downloads, drift, settings

    var id: Self { self }

    static let primary: [Self] = [.overview, .teleprompter, .notch, .gestures, .cleanup, .downloads, .drift]

    var title: String {
        switch self {
        case .overview: "Overview"
        case .teleprompter: "Teleprompter"
        case .notch: "Notch"
        case .gestures: "Trackpad"
        case .cleanup: "Cleanup"
        case .downloads: "Downloads"
        case .drift: "Drift"
        case .settings: "Settings"
        }
    }

    var icon: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .teleprompter: "text.alignleft"
        case .notch: "macbook"
        case .gestures: "hand.draw"
        case .cleanup: "sparkles"
        case .downloads: "arrow.down.to.line"
        case .drift: "photo.on.rectangle.angled"
        case .settings: "gearshape"
        }
    }

    var color: Color {
        switch self {
        case .overview, .teleprompter: .orbitAccent
        case .notch: .orbitCyan
        case .gestures: .orbitAmber
        case .cleanup: .orbitMint
        case .downloads: .orbitBlue
        case .drift: .orbitAccent
        case .settings: .secondary
        }
    }

    var shortcut: KeyEquivalent {
        KeyEquivalent(Character(String((Self.primary.firstIndex(of: self) ?? 0) + 1)))
    }
}

enum OrbitAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: Self { self }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum NotchShapeStyle: String, CaseIterable, Identifiable {
    case auto = "Auto"
    case notch = "Notch"
    case pill = "Dynamic Island Pill"

    var id: Self { self }

    func isPill(hasCutout: Bool) -> Bool {
        switch self {
        case .auto: !hasCutout
        case .notch: false
        case .pill: true
        }
    }
}

struct NotchDimensions {
    let minimalistic: Bool
    let widthRange: ClosedRange<Double>
    let heightRange: ClosedRange<Double>
    var width: Double
    var height: Double

    init(minimalistic: Bool, defaults: UserDefaults) {
        self.minimalistic = minimalistic
        widthRange = minimalistic ? 400...600 : 460...800
        heightRange = minimalistic ? 130...200 : 160...280
        // Preserve existing standard preferences and the original 440 × 130 minimal preset.
        let savedWidth = defaults.object(forKey: minimalistic ? "notch.minimalWidth" : "notch.width") as? Double
        let savedHeight = defaults.object(forKey: minimalistic ? "notch.minimalHeight" : "notch.height") as? Double
        width = min(widthRange.upperBound, max(widthRange.lowerBound, savedWidth ?? (minimalistic ? 440 : 640)))
        height = min(heightRange.upperBound, max(heightRange.lowerBound, savedHeight ?? (minimalistic ? 130 : 200)))
    }

    func save(to defaults: UserDefaults) {
        defaults.set(width, forKey: minimalistic ? "notch.minimalWidth" : "notch.width")
        defaults.set(height, forKey: minimalistic ? "notch.minimalHeight" : "notch.height")
    }
}

enum NotchTab: String, CaseIterable, Identifiable {
    case home = "Home"
    case shelf = "Shelf"
    case timer = "Timer"
    case clipboard = "Clipboard"
    case notes = "Notes"
    case stats = "Stats"
    case colorPicker = "Color"

    var id: Self { self }

    var icon: String {
        switch self {
        case .home: "house"
        case .shelf: "tray.full"
        case .timer: "timer"
        case .clipboard: "clipboard"
        case .notes: "note.text"
        case .stats: "chart.xyaxis.line"
        case .colorPicker: "eyedropper"
        }
    }
}

@MainActor @Observable
final class WorkspaceModel {
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var started = false
    @ObservationIgnored private var termination: NSObjectProtocol?
    @ObservationIgnored private var openWorkspace: (() -> Void)?

    var selected: WorkspacePage = .overview
    let prompter = PrompterModel()
    let activity = NotchActivity()
    let gestures = GestureController()
    let cleanup = CleanupModel()
    let drift = DriftModel()
    let downloads = DownloadManager()
    let notchPanel = NotchPanelController()

    var appearance: OrbitAppearance {
        didSet {
            defaults.set(appearance.rawValue, forKey: "workspace.appearance")
            if started { applyAppearance() }
        }
    }

    var notchEnabled: Bool {
        didSet {
            defaults.set(notchEnabled, forKey: "notch.enabled")
            if started { updateNotch() }
        }
    }

    var notchOpensOnHover: Bool {
        didSet {
            defaults.set(notchOpensOnHover, forKey: "notch.opensOnHover")
            applyNotchInteraction()
        }
    }

    var notchHoverDelay: Double {
        didSet {
            defaults.set(notchHoverDelay, forKey: "notch.hoverDelay")
            applyNotchInteraction()
        }
    }

    var notchShowTimer: Bool {
        didSet { defaults.set(notchShowTimer, forKey: "notch.showTimer") }
    }

    var notchShowBattery: Bool {
        didSet { defaults.set(notchShowBattery, forKey: "notch.showBattery") }
    }

    var notchShowDownloads: Bool {
        didSet { defaults.set(notchShowDownloads, forKey: "notch.showDownloads") }
    }

    var notchShowCPU: Bool {
        didSet { defaults.set(notchShowCPU, forKey: "notch.showCPU") }
    }

    var notchShowMedia: Bool {
        didSet { defaults.set(notchShowMedia, forKey: "notch.showMedia") }
    }

    var launchAtLogin: Bool {
        didSet {
            defaults.set(launchAtLogin, forKey: "workspace.launchAtLogin")
            if started { applyLaunchAtLogin() }
        }
    }

    var hideDockIcon: Bool {
        didSet {
            defaults.set(hideDockIcon, forKey: "workspace.hideDockIcon")
            if started { applyDockPolicy() }
        }
    }

    var notchTab: NotchTab = .home

    var availableNotchTabs: [NotchTab] {
        NotchTab.allCases.filter { tab in
            switch tab {
            case .home: true
            case .shelf: notchEnableShelf
            case .timer: notchEnableTimerTab
            case .clipboard: notchEnableClipboardTab
            case .notes: notchEnableNotes
            case .stats: notchEnableStats
            case .colorPicker: notchEnableColorPicker
            }
        }
    }

    var notchShapeStyle: NotchShapeStyle {
        didSet { defaults.set(notchShapeStyle.rawValue, forKey: "notch.shapeStyle") }
    }
    var notchUseLiquidGlass: Bool {
        didSet { defaults.set(notchUseLiquidGlass, forKey: "notch.liquidGlass") }
    }
    var notchMinimalistic: Bool {
        get { notchDimensions.minimalistic }
        set {
            defaults.set(newValue, forKey: "notch.minimalistic")
            notchDimensions = NotchDimensions(minimalistic: newValue, defaults: defaults)
        }
    }
    var notchDimensions: NotchDimensions {
        didSet {
            notchDimensions.save(to: defaults)
            applyNotchInteraction()
        }
    }
    var notchTopRadius: Double {
        didSet {
            defaults.set(notchTopRadius, forKey: "notch.topRadius")
            notchPanel.previewSize()
        }
    }
    var notchBottomRadius: Double {
        didSet {
            defaults.set(notchBottomRadius, forKey: "notch.bottomRadius")
            notchPanel.previewSize()
        }
    }
    var notchHaptics: Bool {
        didSet { defaults.set(notchHaptics, forKey: "notch.haptics") }
    }
    var notchEnableShelf: Bool {
        didSet { defaults.set(notchEnableShelf, forKey: "notch.tab.shelf") }
    }
    var notchEnableTimerTab: Bool {
        didSet { defaults.set(notchEnableTimerTab, forKey: "notch.tab.timer") }
    }
    var notchEnableClipboardTab: Bool {
        didSet { defaults.set(notchEnableClipboardTab, forKey: "notch.tab.clipboard") }
    }
    var notchEnableNotes: Bool {
        didSet { defaults.set(notchEnableNotes, forKey: "notch.tab.notes") }
    }
    var notchEnableStats: Bool {
        didSet { defaults.set(notchEnableStats, forKey: "notch.tab.stats") }
    }
    var notchEnableColorPicker: Bool {
        didSet { defaults.set(notchEnableColorPicker, forKey: "notch.tab.colorPicker") }
    }

    init() {
        appearance = OrbitAppearance(rawValue: UserDefaults.standard.string(forKey: "workspace.appearance") ?? "") ?? .dark
        notchEnabled = UserDefaults.standard.bool(forKey: "notch.enabled")
        notchOpensOnHover = UserDefaults.standard.object(forKey: "notch.opensOnHover") as? Bool ?? true
        notchHoverDelay = min(1, max(0, UserDefaults.standard.object(forKey: "notch.hoverDelay") as? Double ?? 0.12))
        notchShowTimer = UserDefaults.standard.object(forKey: "notch.showTimer") as? Bool ?? true
        notchShowBattery = UserDefaults.standard.object(forKey: "notch.showBattery") as? Bool ?? true
        notchShowDownloads = UserDefaults.standard.object(forKey: "notch.showDownloads") as? Bool ?? true
        notchShowCPU = UserDefaults.standard.object(forKey: "notch.showCPU") as? Bool ?? true
        notchShowMedia = UserDefaults.standard.object(forKey: "notch.showMedia") as? Bool ?? true
        launchAtLogin = UserDefaults.standard.bool(forKey: "workspace.launchAtLogin")
        hideDockIcon = UserDefaults.standard.bool(forKey: "workspace.hideDockIcon")
        notchShapeStyle = NotchShapeStyle(rawValue: UserDefaults.standard.string(forKey: "notch.shapeStyle") ?? "") ?? .auto
        notchUseLiquidGlass = UserDefaults.standard.object(forKey: "notch.liquidGlass") as? Bool ?? true
        notchDimensions = NotchDimensions(minimalistic: UserDefaults.standard.bool(forKey: "notch.minimalistic"),
                                          defaults: .standard)
        notchTopRadius = min(36, max(4, UserDefaults.standard.object(forKey: "notch.topRadius") as? Double ?? 19))
        notchBottomRadius = min(40, max(8, UserDefaults.standard.object(forKey: "notch.bottomRadius") as? Double ?? 24))
        notchHaptics = UserDefaults.standard.object(forKey: "notch.haptics") as? Bool ?? true
        notchEnableShelf = UserDefaults.standard.object(forKey: "notch.tab.shelf") as? Bool ?? true
        notchEnableTimerTab = UserDefaults.standard.object(forKey: "notch.tab.timer") as? Bool ?? true
        notchEnableClipboardTab = UserDefaults.standard.object(forKey: "notch.tab.clipboard") as? Bool ?? true
        notchEnableNotes = UserDefaults.standard.object(forKey: "notch.tab.notes") as? Bool ?? true
        notchEnableStats = UserDefaults.standard.object(forKey: "notch.tab.stats") as? Bool ?? true
        notchEnableColorPicker = UserDefaults.standard.object(forKey: "notch.tab.colorPicker") as? Bool ?? true
    }

    func attach(openWorkspace: @escaping () -> Void) {
        self.openWorkspace = openWorkspace
        guard !started else { return }
        started = true

        notchPanel.root = { [weak self] presentation in
            guard let self else { return AnyView(EmptyView()) }
            return AnyView(NotchOverlayView(workspace: self, presentation: presentation) { [weak self] in
                self?.notchPanel.open()
            })
        }
        applyNotchInteraction()
        prompter.onPresentationChange = { [weak self] in self?.updateNotch() }
        gestures.start()
        activity.start()
        downloads.start()
        applyAppearance()
        applyDockPolicy()
        updateNotch()
        termination = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.prompter.saveDraft()
                self?.prompter.stop()
                self?.gestures.stop()
                self?.activity.stop()
            }
        }
    }

    func navigate(_ page: WorkspacePage) {
        selected = page
        openWorkspace?()
    }

    private func updateNotch() {
        notchPanel.isEnabled = notchEnabled && !prompter.isPresenting
    }

    private func applyNotchInteraction() {
        notchPanel.configure(
            opensOnHover: notchOpensOnHover,
            hoverDelay: notchHoverDelay,
            expandedWidth: notchDimensions.width,
            expandedHeight: notchDimensions.height
        )
    }

    private func applyAppearance() {
        switch appearance {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    private func applyDockPolicy() {
        NSApp.setActivationPolicy(hideDockIcon ? .accessory : .regular)
    }

    private func applyLaunchAtLogin() {
        do {
            if launchAtLogin {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
