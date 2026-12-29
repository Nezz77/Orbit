import AppKit
import SwiftUI
@testable import Orbit

@main @MainActor
struct NotchResizeTests {
    static func checkPreferences() {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(730.0, forKey: "notch.width")
        defaults.set(240.0, forKey: "notch.height")
        var minimal = NotchDimensions(minimalistic: true, defaults: defaults)
        precondition(minimal.width == 440 && minimal.height == 130)
        minimal.width = 485
        minimal.height = 157
        minimal.save(to: defaults)
        let standard = NotchDimensions(minimalistic: false, defaults: defaults)
        precondition(standard.width == 730 && standard.height == 240)
        let restored = NotchDimensions(minimalistic: true, defaults: defaults)
        precondition(restored.width == 485 && restored.height == 157)
    }

    static func main() async throws {
        checkPreferences()
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let controller = NotchPanelController()
        var presentations: [NotchPresentation] = []
        controller.root = { presentation in
            presentations.append(presentation)
            return AnyView(Color.clear)
        }
        func resize(_ width: Double, _ height: Double) {
            controller.configure(opensOnHover: false, hoverDelay: 0.12, expandedWidth: width, expandedHeight: height)
        }
        resize(640, 200)
        controller.isEnabled = true
        defer { controller.isEnabled = false }
        let panel = app.windows.first { $0 is NotchPanel && $0.isVisible }!
        let state = presentations[0]
        let compact = state.geometry.compactSize
        precondition(!state.showsControls)

        controller.setSizeEditing(true)
        for (width, height) in [(720.0, 280.0), (440, 130), (485, 157)] {
            resize(width, height)
            let geometry = state.geometry
            precondition(state.showsControls && panel.ignoresMouseEvents)
            precondition(geometry.compactSize == compact)
            precondition(geometry.expandedSize == CGSize(width: width, height: compact.height + height))
            precondition(panel.frame.size == geometry.windowFrame.size)
            precondition(abs(panel.frame.midX - geometry.centerX) < 1 && panel.frame.maxY == geometry.displayFrame.maxY)
        }
        // Pause longer than the release delay, then resume without moving the pointer to the notch.
        try await Task.sleep(for: .milliseconds(900))
        precondition(state.showsControls && !state.isExpanded && presentations.count == 1)
        controller.setSizeEditing(false)
        try await Task.sleep(for: .milliseconds(900))
        precondition(!state.showsControls)

        resize(650, 201) // A keyboard change has no drag lifecycle.
        precondition(state.showsControls)
        controller.endSizePreview()
        controller.open()
        resize(660, 202)
        precondition(state.isExpanded)
        controller.isEnabled = false
        resize(670, 203)
        precondition(!panel.isVisible && !state.isPreviewingSize && presentations.count == 1)
        controller.isEnabled = true
        precondition(presentations.count == 2 && !presentations[1].showsControls)
        precondition(presentations[1].geometry.expandedSize.width == 670)
        print("Notch resize, alignment, preview lifecycle and per-mode preferences passed")
    }
}
