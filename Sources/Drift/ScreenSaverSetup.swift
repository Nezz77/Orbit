import AppKit

struct ScreenSaverSetup {
    static let standard = ScreenSaverSetup(
        source: Bundle.main.resourceURL!.appendingPathComponent("OrbitDrift.saver"),
        destination: Storage.home.appendingPathComponent("Library/Screen Savers/OrbitDrift.saver")
    )

    let source: URL
    let destination: URL
    var wallpaperIndex = Storage.home.appendingPathComponent("Library/Application Support/com.apple.wallpaper/Store/Index.plist")
    private let identifier = "com.nezz77.orbit.drift.saver"

    enum Status {
        case selected, notSelected, mixed, unknown, needsRepair
    }

    private typealias Plist = [String: Any]

    // Installation and selection are separate. Treat the undocumented wallpaper
    // store as a read-only hint and never assume success if its format changes.
    func status() -> Status {
        guard let bundle = Bundle(url: destination), bundle.bundleIdentifier == identifier,
              let executable = bundle.executableURL,
              FileManager.default.isExecutableFile(atPath: executable.path) else { return .needsRepair }
        guard let data = try? Data(contentsOf: wallpaperIndex),
              let index = Self.plist(data) else { return .unknown }

        var selections: [Status] = []
        func collect(_ scope: Plist) {
            if let project = scope["Idle"] as? Plist ?? scope["Linked"] as? Plist {
                if let content = project["Content"] as? Plist,
                   let choices = content["Choices"] as? [Plist], !choices.isEmpty {
                    selections.append(contentsOf: choices.map(selection))
                } else {
                    selections.append(.unknown)
                }
            }
            for key in ["Displays", "Spaces"] {
                if let overrides = scope[key] as? [String: Plist] {
                    for override in overrides.values { collect(override) }
                }
            }
            if let shared = scope["Default"] as? Plist { collect(shared) }
        }
        if let shared = index["AllSpacesAndDisplays"] as? Plist { collect(shared) }
        collect(index)
        if selections.isEmpty, let fallback = index["SystemDefault"] as? Plist { collect(fallback) }
        guard let first = selections.first, !selections.contains(.unknown) else { return .unknown }
        return selections.allSatisfy { $0 == first } ? first : .mixed
    }

    private static func plist(_ data: Data) -> Plist? {
        (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? Plist
    }

    private func selection(_ choice: Plist) -> Status {
        guard let provider = choice["Provider"] as? String else { return .unknown }
        guard provider == "com.apple.wallpaper.choice.screen-saver" else { return .notSelected }
        guard let data = choice["Configuration"] as? Data,
              let module = Self.plist(data)?["module"] as? Plist,
              let relative = module["relative"] as? String,
              let url = URL(string: relative), url.isFileURL else { return .unknown }
        return url.standardizedFileURL.path == destination.standardizedFileURL.path ? .selected : .notSelected
    }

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
        let wallpaper = "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension"
        if !NSWorkspace.shared.open(URL(string: wallpaper + "?ScreenSaver")!) {
            NSWorkspace.shared.open(URL(string: wallpaper)!)
        }
    }

    static let instructions = "In System Settings → Wallpaper → Screen Saver, choose Custom. Under Other, select Orbit Drift, then return to Orbit."
    static let settingsName = "Screen Saver"
    static let resetInstructions = "In Wallpaper → Screen Saver, choose Automatic or your previous screen saver."
}
