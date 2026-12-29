import Foundation
import AVFoundation

struct DriftError: LocalizedError {
    var message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum Framing: String, Codable, CaseIterable {
    case fill = "Fill screen"
    case fit = "Fit to screen"
    case stretch = "Stretch"

    var gravity: AVLayerVideoGravity {
        switch self {
        case .fill: return .resizeAspectFill
        case .fit: return .resizeAspect
        case .stretch: return .resize
        }
    }
}

enum Destination: String, CaseIterable {
    case desktop = "Desktop"
    case lock = "Lock Screen"
    case both = "Both"

    var symbol: String {
        switch self {
        case .desktop: return "desktopcomputer"
        case .lock: return "lock"
        case .both: return "rectangle.on.rectangle"
        }
    }
}

struct Wallpaper: Identifiable, Codable, Equatable {
    let id: String
    let name: String
    let ext: String
    let width: Int
    let height: Int
    let seconds: Double

    static let collection = ["Afterglow", "Borealis", "Ember", "Moonrise"].map {
        Wallpaper(id: $0, name: $0, ext: "mp4", width: 1920, height: 1080, seconds: 12)
    }

    var original: Bool { Self.collection.contains { $0.id == id } }
    var filename: String { id + "." + ext }
    var duration: String { Self.timestamp(seconds.rounded()) }

    static func timestamp(_ value: Double) -> String {
        let total = Int(max(0, value))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct Assignment: Codable, Equatable {
    var id: String
    var framing: Framing
}

struct Library: Codable, Equatable {
    var imports: [Wallpaper] = []
    var favorites: Set<String> = []
    var desktop: Assignment?
    var lock: Assignment?
    var all: [Wallpaper] { imports + Wallpaper.collection }

    func item(_ id: String?) -> Wallpaper? { all.first { $0.id == id } }

    mutating func assign(_ wallpaper: Wallpaper, to target: Destination, framing: Framing) {
        let assignment = Assignment(id: wallpaper.id, framing: framing)
        if target != .lock { desktop = assignment }
        if target != .desktop { lock = assignment }
    }

    func inUse(_ id: String) -> Bool { desktop?.id == id || lock?.id == id }
}

struct Storage {
    let root: URL
    let samples: URL

    // The screen saver host has a container-specific NSHomeDirectory.
    // Look up the logged-in account's real home for our read-only media.
    static var home: URL {
        if let path = getpwuid(getuid())?.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: path), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    static var standard: Storage {
        Storage(root: home.appendingPathComponent("Library/Application Support/Orbit/Drift"),
                samples: (Bundle.main.resourceURL ?? home).appendingPathComponent("Wallpapers"))
    }

    var media: URL { root.appendingPathComponent("Media") }
    var index: URL { root.appendingPathComponent("Library.json") }

    func prepare() throws {
        try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
    }

    func read() throws -> Library {
        guard FileManager.default.fileExists(atPath: index.path) else { return Library() }
        let contents = try JSONDecoder().decode(Library.self, from: Data(contentsOf: index))
        guard contents.imports.allSatisfy({
            UUID(uuidString: $0.id) != nil && !$0.ext.isEmpty && $0.ext.allSatisfy { $0.isLetter || $0.isNumber }
            && $0.seconds.isFinite && $0.seconds > 0 && $0.seconds < 1e9
        }) else { throw DriftError("Drift couldn’t read the wallpaper library.") }
        return contents
    }

    func write(_ value: Library) throws {
        try prepare()
        try JSONEncoder().encode(value).write(to: index, options: .atomic)
    }

    func movie(_ item: Wallpaper) -> URL {
        (item.original ? samples : media).appendingPathComponent(item.filename)
    }

    func thumbnail(_ item: Wallpaper) -> URL {
        (item.original ? samples : media).appendingPathComponent(item.id + ".jpg")
    }

    func lockMovie(_ item: Wallpaper) -> URL {
        media.appendingPathComponent(item.filename)
    }

    func hasLockMovie(_ item: Wallpaper) -> Bool {
        let file = lockMovie(item)
        guard let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              info.isRegularFile == true, let size = info.fileSize, size > 0,
              FileManager.default.isReadableFile(atPath: file.path) else { return false }
        if item.original, let expected = try? movie(item).resourceValues(forKeys: [.fileSizeKey]).fileSize {
            return size == expected
        }
        return true
    }

    // Keep a local copy for the screen saver even if the app moves or quits.
    func prepareLock(_ item: Wallpaper) throws {
        try prepare()
        let destination = lockMovie(item)
        if hasLockMovie(item) { return }
        guard item.original else { throw DriftError("The Lock Screen video is missing or unreadable. Import it again.") }
        let fm = FileManager.default
        let exists = fm.fileExists(atPath: destination.path)
        if exists, try destination.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile != true {
            throw DriftError("Check the Lock Screen video in the Drift media folder.")
        }
        let temporary = media.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: temporary) }
        try fm.copyItem(at: movie(item), to: temporary)
        if exists { _ = try fm.replaceItemAt(destination, withItemAt: temporary) }
        else { try fm.moveItem(at: temporary, to: destination) }
    }

    func discard(_ item: Wallpaper) {
        guard !item.original else { return }
        for file in [movie(item), thumbnail(item)] { try? FileManager.default.removeItem(at: file) }
    }
}
