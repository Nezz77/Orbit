import Foundation

extension QueueTest {
    @MainActor static func testSegments(base: String, directory: URL, defaults: UserDefaults) async throws {
        let mib: Int64 = 1 << 20
        var table = PrismSegmentTable(size: 12 * mib)
        precondition(table.acquire() == 0)
        precondition(table.request(0, limit: 8 * mib) == 0..<(8 * mib))
        precondition(table.acquire() == 1 && table.segments[1].start == 8 * mib)
        table.advance(0, bytes: 3123)
        precondition(table.acquire() == 2 && table.segments[2].start % 4096 == 0)
        table.release(1)
        precondition(table.acquire() == 1)
        precondition(PrismSegmentTable(restoring: table.segments, size: 12 * mib)?.written == 3123)
        var broken = table.segments
        broken[0].end += 1
        precondition(PrismSegmentTable(restoring: broken, size: 12 * mib) == nil)

        let expected = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]).appending(path: "expected.bin"))
        let storage = directory.appending(path: "segmented")
        // Never trust metadata claiming more bytes than the partial file contains.
        let corrupt = PrismFiles(storage: storage, id: UUID())
        let shortFile = try corrupt.open(resume: false)
        let source = URL(string: base + "/small")!
        try corrupt.save(.init(source: source, name: "test.bin", total: 100, validator: nil,
                               segments: [.init(start: 0, pos: 50, end: 100)]), handle: shortFile)
        try shortFile.close()
        precondition(corrupt.restore(source: source) == nil)
        corrupt.discard()
        var manager = DownloadManager(storage: storage, defaults: defaults)
        precondition(manager.connectionsPerFile == 8)
        manager.folder = directory
        manager.maxConcurrent = 1
        manager.soundOnComplete = false
        manager.connectionsPerFile = 4
        manager.start()

        func stats(_ route: String) async throws -> [String: Int] {
            let url = URL(string: base + "/stats/" + route)!
            let (data, _) = try await URLSession.shared.data(from: url)
            return try JSONDecoder().decode([String: Int].self, from: data)
        }
        func wait(_ condition: () -> Bool) async throws {
            for _ in 0..<600 {
                if condition() { return }
                try await Task.sleep(for: .milliseconds(20))
            }
            fatalError("Timed out waiting for \(manager.items[0])")
        }
        func checkFile(_ route: String, size: Int? = nil) async throws -> [String: Int] {
            try await wait { manager.activeCount == 0 }
            let item = manager.items[0]
            guard item.phase == .completed, let output = item.savedFile else { fatalError("\(item)") }
            let bytes = try Data(contentsOf: output)
            precondition(bytes == expected.prefix(size ?? expected.count), "Wrong bytes for \(route)")
            precondition(bytes.count == item.received && item.received == item.total)
            let files = PrismFiles(storage: storage, id: item.id)
            for url in [files.state, files.part, files.stage] {
                precondition(!FileManager.default.fileExists(atPath: url.path))
            }
            let counts = try await stats(route)
            print(route, bytes.count, "bytes verified.", counts["range"] ?? 0, "range requests,", counts["peak"] ?? 0, "peak requests")
            return counts
        }

        precondition(manager.add(base + "/resume"))
        let id = manager.items[0].id
        try await wait { manager.items[0].received > 0 && manager.connections[id] == 4 }
        manager.pause(id)
        try await wait { manager.items[0].phase == .paused }
        let saved = manager.items[0]
        precondition(saved.hasResumeData && saved.received > 0 && saved.received < expected.count)
        manager = DownloadManager(storage: storage, defaults: defaults)
        precondition(manager.items[0].received == saved.received && manager.items[0].hasResumeData)
        precondition(manager.connectionsPerFile == 4)
        manager.start()
        manager.resume(id)
        let resumed = try await checkFile("resume")
        precondition(resumed["first"] == 1 && resumed["peak"]! >= 4 && resumed["validated"]! >= 4)
        precondition(manager.items[0].name == "segments.bin")

        for route in ["fast", "ignored", "invalid", "changed", "limited", "drop", "single"] {
            manager.connectionsPerFile = route == "single" ? 1 : 8
            precondition(manager.add(base + "/" + route))
            let counts = try await checkFile(route)
            switch route {
            case "fast": precondition((counts["peak"] ?? 0) > 4 && counts["full"] == nil)
            case "ignored": precondition(counts["range"] == 1 && counts["full"] == nil)
            case "invalid", "changed": precondition(counts["full"] == 1)
            case "limited", "drop": precondition(counts["fault"] == 1 && counts["full"] == nil)
            case "single": precondition(counts["range"] == nil && counts["full"] == 1)
            default: break
            }
        }

        // Simulate an app exit with an on-disk checkpoint and no HTTP validator.
        for changed in [false, true] {
            manager.autoStart = false
            manager.connectionsPerFile = 4
            precondition(manager.add(base + "/unvalidated"))
            let item = manager.items[0]
            let files = PrismFiles(storage: storage, id: item.id)
            let handle = try files.open(resume: false)
            let content = changed ? Data(repeating: 0, count: 100000) : expected.prefix(100000)
            try handle.write(contentsOf: content)
            let total = Int64(expected.count)
            try files.save(.init(source: item.source, name: item.name, total: total, validator: nil,
                                 segments: [.init(start: 0, pos: 100000, end: total)]), handle: handle)
            try handle.close()
            manager.resume(item.id)
            let counts = try await checkFile("unvalidated")
            precondition(counts["overlap"] == (changed ? 2 : 1))
            precondition((counts["full"] ?? 0) == (changed ? 1 : 0))
        }
        manager.autoStart = true
        precondition(manager.add(base + "/small"))
        let small = try await checkFile("small", size: 1048575)
        precondition(small["range"] == 1 && small["full"] == nil)
        precondition(manager.add(base + "/stream"))
        let stream = try await checkFile("stream")
        precondition(stream["range"] == 1 && stream["full"] == nil)
        precondition(manager.add(base + "/straggler"))
        let raced = try await checkFile("straggler", size: 3 * 1024 * 1024)
        precondition(raced["race"] == 1)
        precondition(manager.add(base + "/resume"))
        try await wait { manager.items[0].received > 0 }
        manager.prepareForTermination()
        let reopened = DownloadManager(storage: storage, defaults: defaults)
        let interrupted = reopened.items[0]
        precondition(interrupted.phase == .paused && interrupted.hasResumeData && interrupted.received > 0)
        reopened.remove(interrupted.id)
        let removed = PrismFiles(storage: storage, id: interrupted.id)
        precondition(!FileManager.default.fileExists(atPath: removed.part.path))
        precondition(!FileManager.default.fileExists(atPath: removed.state.path))
        print("Segment scheduling, exact output, restart, resume and fallback checks passed")
    }
}
