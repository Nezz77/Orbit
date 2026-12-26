import AppKit

struct ScreenSaverSetup {
    static let standard = ScreenSaverSetup(
        source: Bundle.main.resourceURL!.appendingPathComponent("OrbitDrift.saver"),
        destination: Storage.home.appendingPathComponent("Library/Screen Savers/OrbitDrift.saver")
    )

    let source: URL
    let destination: URL
    private let identifier = "com.nezz77.orbit.drift.saver"

    func install() throws {
        let fm = FileManager.default
        guard Bundle(url: source)?.bundleIdentifier == identifier else {
            throw DriftError("The screen saver is missing from this copy of Orbit.")
        }
        let folder = destination.deletingLastPathComponent()
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let exists = fm.fileExists(atPath: destination.path)
        if exists {
            guard Bundle(url: destination)?.bundleIdentifier == identifier,
                  try destination.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
                throw DriftError("Another screen saver named Orbit Drift is installed. Rename it before continuing.")
            }
            if fm.contentsEqual(atPath: source.path, andPath: destination.path) { return }
        }
        let temporary = folder.appendingPathComponent(".drift-" + UUID().uuidString)
        defer { try? fm.removeItem(at: temporary) }
        try fm.copyItem(at: source, to: temporary)
        if exists { _ = try fm.replaceItemAt(destination, withItemAt: temporary) }
        else { try fm.moveItem(at: temporary, to: destination) }
    }

    @MainActor
    static func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension")!)
    }

    static let instructions = "In System Settings, open Wallpaper → Screen Saver. Choose Custom and select Orbit Drift under Other."
    static let settingsName = "System Settings"
    static let resetInstructions = "In Wallpaper → Screen Saver, choose Automatic or your previous screen saver."
}
