import SwiftUI

enum CollectionFilter: String, CaseIterable {
    case all = "All"
    case imported = "Imported"
    case favorites = "Favorites"
}

enum DriftSheet: String, Identifiable {
    case settings, setup, reset
    var id: String { rawValue }
}

@MainActor
final class DriftModel: ObservableObject {
    let desktop = Desktop()
    let files: Storage
    let saver: ScreenSaverSetup
    @Published private(set) var library = Library()
    @Published private(set) var lockStatus: ScreenSaverSetup.Status?
    @Published var selection = Wallpaper.collection[0]
    @Published var target = Destination.desktop
    @Published var framing = Framing.fill
    @Published var filter = CollectionFilter.all
    @Published var sheet: DriftSheet?
    @Published var resetTarget = Destination.desktop
    @Published var problem: String?
    @Published var progress: String?
    @Published var notice: String?
    @Published var pendingRemoval: Wallpaper?
    @Published var paused = false { didSet { desktop.paused = paused } }
    @Published var previewVisible = true
    @Published var previewPlaying = true
    @Published var expanded = false
    private var canWrite = true
    private var noticeTask: Task<Void, Never>?

    init(files: Storage = .standard, saver: ScreenSaverSetup = .standard) {
        self.files = files
        self.saver = saver
        do {
            library = try files.read()
            refreshLockStatus()
            if let choice = library.desktop, let item = library.item(choice.id) {
                select(item)
                try startDesktop(item, framing: choice.framing)
            } else if let item = library.item(library.lock?.id) {
                select(item)
                target = .lock
            } else if let latest = library.imports.first { select(latest) }
        } catch {
            canWrite = (try? files.read()) != nil
            problem = error.localizedDescription
        }
    }

    var visible: [Wallpaper] {
        switch filter {
        case .all: return library.all
        case .favorites: return library.all.filter { library.favorites.contains($0.id) }
        case .imported: return library.imports
        }
    }

    func select(_ item: Wallpaper) {
        selection = item
        previewPlaying = true
        let assignments = target == .lock ? [library.lock, library.desktop] : [library.desktop, library.lock]
        if let choice = assignments.compactMap({ $0 }).first(where: { $0.id == item.id }) {
            framing = choice.framing
        }
    }

    func selectCurrent(_ destination: Destination) {
        target = destination
        let assignment = target == .lock ? library.lock : library.desktop
        if let assignment, let item = library.item(assignment.id) {
            filter = .all
            select(item)
            framing = assignment.framing
        }
    }

    func message(_ text: String) {
        noticeTask?.cancel()
        notice = text
        noticeTask = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled { notice = nil }
        }
    }

    private func persist(_ next: Library) throws {
        guard canWrite else { throw DriftError("Check Library.json in the Drift folder before saving changes.") }
        try files.write(next)
        library = next
    }

    func openPicker() {
        guard progress == nil else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Importer.types
        panel.allowsMultipleSelection = true
        panel.prompt = "Import"
        panel.message = "Choose videos or animated images. For a Live Photo, import its MOV file. Drift keeps a local copy."
        if panel.runModal() == .OK { importFiles(panel.urls) }
    }

    func importFiles(_ sources: [URL]) {
        guard !sources.isEmpty else { return }
        guard progress == nil else { message("Wait for the current import to finish."); return }
        progress = "Importing…"
        Task {
            var failures: [String] = []
            var count = 0
            for (i, source) in sources.enumerated() {
                progress = "Importing \(i + 1) of \(sources.count)…"
                do {
                    let item = try await Importer(storage: files).add(source)
                    var next = library
                    next.imports.insert(item, at: 0)
                    do { try persist(next) }
                    catch { files.discard(item); throw error }
                    filter = .all
                    select(item)
                    count += 1
                } catch {
                    failures.append("\(source.lastPathComponent) — \(error.localizedDescription)")
                }
            }
            progress = nil
            if count > 0 { message(count == 1 ? "Wallpaper imported" : "\(count) wallpapers imported") }
            if !failures.isEmpty { problem = failures.prefix(5).joined(separator: "\n") }
        }
    }

    func favorite(_ item: Wallpaper) {
        var next = library
        if !next.favorites.insert(item.id).inserted { next.favorites.remove(item.id) }
        do { try persist(next) } catch { problem = error.localizedDescription }
    }

    func remove(_ item: Wallpaper) {
        guard !item.original else { return }
        guard !library.inUse(item.id) else {
            problem = "This wallpaper is assigned. Use Reset Wallpaper or choose a replacement before removing it."
            return
        }
        do {
            var next = library
            next.imports.removeAll { $0.id == item.id }
            next.favorites.remove(item.id)
            try persist(next)
            if selection.id == item.id { select(visible.first ?? next.all[0]) }
            files.discard(item)
        } catch { problem = error.localizedDescription }
    }

    private func startDesktop(_ item: Wallpaper, framing: Framing) throws {
        guard FileManager.default.isReadableFile(atPath: files.movie(item).path) else {
            throw DriftError("This wallpaper is missing. Import it again or choose a different one.")
        }
        paused = false
        desktop.set(files.movie(item), framing: framing)
    }

    var needsLockSetup: Bool { library.lock != nil && lockStatus != .selected }

    func refreshLockStatus() {
        let status: ScreenSaverSetup.Status?
        if let choice = library.lock {
            if let item = library.item(choice.id), files.hasLockMovie(item) {
                status = saver.status()
            } else {
                status = .needsRepair
            }
        } else {
            status = nil
        }
        if status != lockStatus { lockStatus = status }
    }

    private func prepareSaver(for item: Wallpaper) throws {
        try files.prepareLock(item)
        try saver.install()
    }

    func repairLock() {
        guard let item = library.item(library.lock?.id) else {
            problem = "Choose a new Lock Screen video in the library."
            return
        }
        do {
            try prepareSaver(for: item)
            notifySaver()
            refreshLockStatus()
        } catch { problem = error.localizedDescription }
    }

    func apply() {
        do {
            guard FileManager.default.isReadableFile(atPath: files.movie(selection).path) else {
                throw DriftError("The wallpaper file is missing. Import it again.")
            }
            if target != .desktop { try prepareSaver(for: selection) }
            var next = library
            next.assign(selection, to: target, framing: framing)
            try persist(next)
            if target != .lock { try startDesktop(selection, framing: framing) }
            if target != .desktop {
                notifySaver()
                refreshLockStatus()
                if needsLockSetup {
                    notice = nil
                    sheet = .setup
                    return
                }
            }
            switch target {
            case .desktop: message("Desktop wallpaper set")
            case .lock: message("Orbit Drift screen saver updated")
            case .both: message("Desktop and screen saver updated")
            }
        } catch { problem = error.localizedDescription }
    }

    var canReset: Bool { library.desktop != nil || library.lock != nil }

    func requestReset(_ preferred: Destination = .desktop) {
        guard canReset else { return }
        if library.lock == nil {
            reset(.desktop)
        } else {
            resetTarget = library.desktop == nil ? .lock : preferred
            sheet = .reset
        }
    }

    // Drift draws above the original macOS wallpaper. Removing the windows
    // reveals each Space's current wallpaper without rewriting system settings.
    @discardableResult
    func reset(_ destination: Destination) -> Bool {
        do {
            var next = library
            if destination != .lock { next.desktop = nil }
            if destination != .desktop { next.lock = nil }
            try persist(next)
            if destination != .lock {
                desktop.set(nil)
                paused = false
            }
            if destination != .desktop {
                notifySaver()
                refreshLockStatus()
            }
            if sheet == .reset { sheet = nil }
            switch destination {
            case .desktop: message("System wallpaper restored")
            case .lock: message("Lock Screen video cleared")
            case .both: message("System wallpaper restored and Lock Screen video cleared")
            }
            return true
        } catch {
            problem = error.localizedDescription
            return false
        }
    }

    private func notifySaver() {
        DistributedNotificationCenter.default().postNotificationName(.init("com.nezz77.orbit.drift.selectionChanged"),
                                                                    object: nil, userInfo: nil, deliverImmediately: true)
    }

}
