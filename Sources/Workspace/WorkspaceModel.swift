import AppKit
import Observation
import ServiceManagement
import SwiftUI

enum WorkspacePage: String, CaseIterable, Identifiable {
    case overview, teleprompter, notch, gestures, cleanup, downloads, settings

    var id: Self { self }

    static let primary: [Self] = [.overview, .teleprompter, .notch, .gestures, .cleanup, .downloads]

    var title: String {
        switch self {
        case .overview: "Overview"
        case .teleprompter: "Teleprompter"
        case .notch: "Notch"
        case .gestures: "Trackpad"
        case .cleanup: "Cleanup"
        case .downloads: "Downloads"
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
    let downloads = DownloadManager()
    private let notchPanel = NotchPanelController()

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

    init() {
        appearance = OrbitAppearance(rawValue: UserDefaults.standard.string(forKey: "workspace.appearance") ?? "") ?? .system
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
        notchPanel.configure(opensOnHover: notchOpensOnHover, hoverDelay: notchHoverDelay)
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
