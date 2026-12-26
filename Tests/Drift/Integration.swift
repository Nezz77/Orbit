import AppKit
import ScreenSaver
import AVFoundation

@main
@MainActor
struct Integration {
    static var passed = 0
    static func expect(_ condition: Bool, _ label: String) throws {
        if !condition { throw DriftError("Failed — " + label) }
        print("PASS  " + label)
        passed += 1
    }

    static func main() async {
        do {
            try await run()
            print("\(passed) checks passed.")
        } catch {
            print("FAIL  " + error.localizedDescription)
            exit(1)
        }
    }

    static func run() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let fm = FileManager.default
        let project = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        let fixtures = project.appendingPathComponent(".build/fixtures")
        let resources = project.appendingPathComponent("DerivedData/Build/Products/Debug/Orbit.app/Contents/Resources")
        let tmp = fm.temporaryDirectory.appendingPathComponent("DriftTests-" + UUID().uuidString)
        defer { try? fm.removeItem(at: tmp) }
        let store = Storage(root: tmp.appendingPathComponent("Drift"), samples: resources.appendingPathComponent("Wallpapers"))
        let installer = ScreenSaverSetup(source: resources.appendingPathComponent("OrbitDrift.saver"),
                                         destination: tmp.appendingPathComponent("Screen Savers/OrbitDrift.saver"))
        let importer = Importer(storage: store)
        let originals = Wallpaper.collection

        for item in originals {
            let asset = AVURLAsset(url: store.movie(item))
            let duration = try await asset.load(.duration)
            let noAudio = try await asset.loadTracks(withMediaType: .audio).isEmpty
            try expect(noAudio && abs(duration.seconds - item.seconds) < 0.05 &&
                       NSImage(contentsOf: store.thumbnail(item)) != nil, item.name + " movie, timing and poster")
        }
        var imported: [Wallpaper] = []
        for file in ["portrait.mov", "test.gif", "test.png", "test.webm", "test.mkv", "test.mp4", "test.webp"] {
            let source = fixtures.appendingPathComponent(file)
            if !fm.fileExists(atPath: source.path) { continue }
            let item = try await importer.add(source)
            imported.append(item)
            try expect(abs(item.seconds - 1) < 0.1 && NSImage(contentsOf: store.thumbnail(item)) != nil &&
                       fm.fileExists(atPath: store.movie(item).path), "Import " + file + " and generate thumbnail (\(item.seconds) s)")
        }
        try expect(imported.first?.width == 180 && imported.first?.height == 320, "Portrait dimensions")
        try expect(imported.count >= 5, "Fixture coverage")
        let bad = tmp.appendingPathComponent("bad.mp4")
        try Data("no video".utf8).write(to: bad)
        let still = tmp.appendingPathComponent("still.png")
        try fm.copyItem(at: store.thumbnail(originals[0]), to: still)
        for file in [bad, still, store.index] {
            var rejected = false
            do { _ = try await importer.add(file) } catch { rejected = true }
            try expect(rejected, "Reject " + file.lastPathComponent)
        }
        try expect(try fm.contentsOfDirectory(atPath: store.media.path).count == imported.count * 2,
                   "No leftover files from rejected imports")

        var library = Library()
        library.imports = imported
        try store.write(library)
        let model = DriftModel(files: store, saver: installer)
        try expect(model.selection == imported[0] && model.library == library, "Restore persisted library")
        model.select(imported[0])
        model.target = .lock
        model.framing = .fit
        model.apply()
        try expect(model.problem == nil && model.library.desktop == nil && model.library.lock?.id == imported[0].id &&
                   model.desktop.windows.isEmpty && model.sheet == .setup, "Lock Screen only with one-time setup")
        try expect(fm.contentsEqual(atPath: installer.source.path, andPath: installer.destination.path), "Bundled screen saver installed")
        try installer.install()
        try expect(try store.read() == model.library, "Atomic save and repeat installation")

        let rect = NSRect(x: 0, y: 0, width: 400, height: 250)
        guard let saver = OrbitDriftSaver(frame: rect, isPreview: true), let view = saver.subviews.first as? MovieView
        else { throw DriftError("Preview initialization failed") }
        let host = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        host.contentView = saver
        saver.storage = store
        saver.startAnimation()
        try await Task.sleep(nanoseconds: 1_450_000_000)
        try expect(view.url == store.lockMovie(imported[0]) && view.player.isMuted && view.player.rate > 0 &&
                   view.player.currentTime().seconds > 0, "Screen saver plays a silent loop beyond the first movie end")
        saver.stopAnimation()
        try expect(view.player.currentItem == nil, "Screen saver releases playback on stop")
        model.sheet = nil
        let systemWallpapers = NSScreen.screens.map { NSWorkspace.shared.desktopImageURL(for: $0) }
        model.select(originals[1])
        model.target = .desktop
        model.framing = .fill
        model.apply()
        defer { model.desktop.set(nil) }
        try expect(model.library.lock?.id == imported[0].id && model.library.lock?.framing == .fit &&
                   model.library.desktop?.id == originals[1].id, "Desktop change preserves Lock Screen and scaling")
        try expect(!model.desktop.windows.isEmpty && model.desktop.windows.count == NSScreen.screens.count &&
                   model.desktop.windows.allSatisfy {
                       $0.ignoresMouseEvents && $0.level.rawValue < Int(CGWindowLevelForKey(.desktopIconWindow)) &&
                       $0.level.rawValue > Int(CGWindowLevelForKey(.desktopWindow)) &&
                       $0.collectionBehavior.contains(.canJoinAllSpaces)
                   }, "One click-through desktop window per display below icons")
        let player = model.desktop.windows.first?.contentView as? MovieView
        try await Task.sleep(nanoseconds: 600_000_000)
        try expect(player?.isReady == true && player?.player.isMuted == true && (player?.player.currentTime().seconds ?? 0) > 0,
                   "Desktop displays moving, muted video")
        model.paused = true
        try expect(player?.player.rate == 0, "Pause desktop")
        model.paused = false
        try expect(player?.player.rate == 1, "Resume desktop")
        model.target = .both
        model.apply()
        try expect(model.library.desktop == model.library.lock && model.sheet == nil &&
                   fm.fileExists(atPath: store.lockMovie(originals[1]).path), "Both shares a wallpaper, including a copy for the saver")
        model.target = .lock
        model.select(imported[1])
        model.apply()
        try expect(model.library.desktop?.id == originals[1].id && model.library.lock?.id == imported[1].id &&
                   model.desktop.windows.first?.contentView is MovieView, "Lock change preserves the desktop")
        model.requestReset()
        try expect(model.sheet == .reset && model.resetTarget == .desktop &&
                   model.library.desktop != nil && model.library.lock != nil, "Offer independent reset choices when both are assigned")
        model.reset(.desktop)
        try expect(model.desktop.windows.isEmpty && model.library.lock != nil && model.library.desktop == nil,
                   "Restore desktop without changing lock selection")
        model.remove(imported[1])
        try expect(model.problem != nil && fm.fileExists(atPath: store.movie(imported[1]).path), "Keep assigned media")
        model.problem = nil
        model.requestReset()
        try expect(model.sheet == .reset && model.resetTarget == .lock && model.library.lock != nil,
                   "Guide a Lock Screen reset before clearing the saver")
        model.reset(.lock)
        model.favorite(imported[1])
        try expect(try store.read().favorites.contains(imported[1].id), "Favorites persist")
        let preserved = model.library
        model.target = .desktop
        model.apply()
        let video = model.desktop.windows.first?.contentView as? MovieView
        model.paused = true
        model.requestReset()
        try expect(!model.canReset && !model.paused && model.desktop.windows.isEmpty &&
                   video != nil && video?.player.currentItem == nil && model.sheet == nil,
                   "One click removes the paused desktop player")
        try expect(try store.read() == preserved, "Reset keeps imports and favorites and removes the saved assignment")
        let reopened = DriftModel(files: store, saver: installer)
        try expect(!reopened.canReset && reopened.desktop.windows.isEmpty, "Reset persists through relaunch")
        model.target = .both
        model.apply()
        model.sheet = nil
        let currentWindow = model.desktop.windows.first
        model.requestReset(.lock)
        model.reset(.lock)
        try expect(model.desktop.windows.first === currentWindow && currentWindow != nil &&
                   model.library.desktop != nil && model.library.lock == nil, "Lock-only reset leaves desktop playback running")
        model.apply()
        model.sheet = nil
        model.requestReset(.both)
        try expect(model.resetTarget == .both && model.sheet == .reset, "Both destinations can be reset together")
        model.reset(.both)
        try expect(try store.read() == preserved && model.desktop.windows.isEmpty && model.sheet == nil,
                   "Both reset removes only assignments")
        try expect(NSScreen.screens.map { NSWorkspace.shared.desktopImageURL(for: $0) } == systemWallpapers,
                   "Underlying macOS wallpapers stay unchanged")
        model.remove(imported[1])
        try expect(!fm.fileExists(atPath: store.movie(imported[1]).path) &&
                   fm.fileExists(atPath: fixtures.appendingPathComponent("test.gif").path), "Removal keeps the original")
        let blocked = tmp.appendingPathComponent("Other/OrbitDrift.saver")
        try fm.createDirectory(at: blocked, withIntermediateDirectories: true)
        var refused = false
        do { try ScreenSaverSetup(source: installer.source, destination: blocked).install() } catch { refused = true }
        try expect(refused, "Leave unrelated screen savers untouched")
    }
}
