import Foundation

@main struct QueueTest {
    @MainActor static func main() async throws {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let dir = URL.temporaryDirectory.appending(path: suite)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: dir)
            defaults.removePersistentDomain(forName: suite)
        }
        for host in ["www.youtube.com", "youtu.be", "www.instagram.com", "m.facebook.com", "fb.watch"] {
            precondition(VideoDownload.recognizes(URL(string: "https://\(host)/test")!))
        }
        precondition(!VideoDownload.recognizes(URL(string: "https://notyoutube.com/test")!))
        let base = CommandLine.arguments[1]
        try await testSegments(base: base, directory: dir, defaults: defaults)
        let manager = DownloadManager(storage: dir, defaults: defaults)
        manager.folder = dir
        manager.maxConcurrent = 2
        manager.soundOnComplete = false
        manager.useCategoryFolders = true
        manager.start()
        precondition(manager.add(base + "/watch"))
        precondition(manager.add(base + "/watch?2", asVideo: true))
        precondition(!manager.add(base + "/watch"))
        precondition(manager.add(base + "/clip.mp4"))
        precondition(manager.add(base + "/empty"))
        precondition(manager.activeCount == 2)
        let id = manager.items[2].id
        var paused = false
        for _ in 0..<600 {
            try await Task.sleep(for: .milliseconds(100))
            precondition(manager.activeCount <= 2)
            let item = manager.items[2]
            if !paused && item.phase == .downloading && item.received > 0 {
                manager.pause(id)
                paused = true
            } else if item.phase == .paused {
                manager.resume(id)
            }
            if manager.activeCount == 0 && !manager.items.contains(where: { $0.phase == .queued }) { break }
        }
        for item in manager.items { print(item.name, item.phase, item.error ?? "", item.received) }
        guard manager.items.first?.phase == .failed, paused,
              manager.items.dropFirst().allSatisfy({ $0.phase == .completed }),
              Set(manager.items.compactMap(\.savedFile)).count == 3 else { exit(1) }
        let original = try Data(contentsOf: URL(fileURLWithPath: "Resources/Wallpapers/Moonrise.mp4"))
        for item in manager.items.dropFirst() {
            let file = item.savedFile!
            let bytes = try Data(contentsOf: file)
            precondition(file.deletingLastPathComponent().lastPathComponent == "Videos" && bytes == original)
        }
        precondition(manager.add(base + "/sample.m3u8"))
        for _ in 0..<300 {
            if manager.activeCount == 0 { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        let stream = manager.items[0]
        print(stream.name, stream.phase, stream.error ?? "", stream.received)
        guard stream.phase == .completed, stream.received > 1_000_000 else { exit(1) }
        print("Queue and video checks passed")
    }
}
