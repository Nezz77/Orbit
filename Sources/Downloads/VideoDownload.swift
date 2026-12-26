import Foundation

enum VideoDownload {
    static func recognizes(_ url: URL) -> Bool {
        if ["m3u8", "mpd"].contains(url.pathExtension.lowercased()) { return true }
        let host = url.host?.lowercased() ?? ""
        return ["youtube.com", "youtube-nocookie.com", "youtu.be", "instagram.com",
                "facebook.com", "fb.watch", "fb.com", "fb.me", "vimeo.com", "tiktok.com"]
            .contains { host == $0 || host.hasSuffix("." + $0) }
    }

    static func needsExtraction(_ response: HTTPURLResponse, source: URL) -> Bool {
        let mime = response.mimeType?.lowercased() ?? ""
        if ["application/vnd.apple.mpegurl", "application/x-mpegurl", "audio/mpegurl",
            "audio/x-mpegurl", "application/dash+xml"].contains(mime) { return true }
        return ["text/html", "application/xhtml+xml"].contains(mime)
            && !["html", "htm", "xhtml"].contains(source.pathExtension.lowercased())
            && response.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().contains("attachment") != true
    }

    private static let paths = ["/opt/homebrew/bin", "/usr/local/bin"]
    static func tool(_ name: String) -> String? {
        paths.map { $0 + "/" + name }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
    static var isReady: Bool { tool("yt-dlp") != nil && tool("ffmpeg") != nil }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    struct Output {
        let file: URL
        let name: String
        let bytes: Int64
    }

    // One private directory per queue entry keeps partial streams available for retry.
    @MainActor
    static func run(_ process: Process, source: URL, directory: URL, timeout: Int,
                    progress: @escaping @MainActor @Sendable (Int64, Int64?, Int64?) -> Void) async throws -> Output {
        guard let executable = tool("yt-dlp"), isReady else {
            throw Failure(message: "Video tools missing. Install yt-dlp and FFmpeg, then retry.")
        }
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        process.currentDirectoryURL = directory
        process.executableURL = URL(fileURLWithPath: executable)
        process.environment = ["PATH": (paths + ["/usr/bin", "/bin"]).joined(separator: ":"),
                               "HOME": NSHomeDirectory(), "LANG": "en_US.UTF-8"]
        process.arguments = [
            "--ignore-config", "--no-plugin-dirs", "--no-playlist", "--playlist-items", "1",
            "--socket-timeout", String(timeout), "--concurrent-fragments", "4",
            "--abort-on-unavailable-fragments", "--continue", "--no-simulate",
            "--format", "bv*+ba/b/bv", "--format-sort", "ext:mp4:m4a",
            "--output", "media.%(ext)s", "--newline", "--progress", "--progress-delta", "0.3",
            "--progress-template", "download:bytes %(progress.downloaded_bytes)s %(progress.total_bytes,progress.total_bytes_estimate)s %(progress.speed)s",
            "--print", "after_move:result %(filepath)j,%(title)j",
            "--", source.absoluteString
        ]
        let pipe = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        let log = directory.appending(path: "errors.log")
        try Data().write(to: log)
        let errors = try FileHandle(forWritingTo: log)
        defer { try? errors.close(); try? fm.removeItem(at: log) }
        process.standardError = errors
        try process.run()
        var result: String?
        do {
            for try await line in pipe.fileHandleForReading.bytes.lines {
                if line.hasPrefix("result ") { result = String(line.dropFirst(7)) }
                guard line.hasPrefix("bytes ") else { continue }
                let fields = line.split(separator: " ")
                guard fields.count == 4, let bytes = Int64(fields[1]) else { continue }
                let speed = Double(fields[3]).flatMap { Int64(exactly: $0.rounded()) }
                progress(bytes, Int64(fields[2]), speed)
            }
        } catch {
            if process.isRunning { process.interrupt() }
            await Task.detached { process.waitUntilExit() }.value
            throw error
        }
        await Task.detached { process.waitUntilExit() }.value
        guard process.terminationStatus == 0, let result else {
            let message = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            let detail = message.split(separator: "\n").last { $0.hasPrefix("ERROR:") }
            throw Failure(message: detail.map { String($0.dropFirst(7).prefix(350)) }
                          ?? "No downloadable video found. Check that this is a public video link.")
        }

        // Output paths are fixed locally. Only the final display name uses the website title.
        let values = try JSONDecoder().decode([String].self, from: Data("[\(result)]".utf8))
        guard values.count == 2 else { throw DownloadFailure.invalidResponse }
        let ext = URL(fileURLWithPath: values[0]).pathExtension.lowercased()
        guard ["mp4", "webm", "mkv", "mov", "m4v", "flv", "ts", "avi", "3gp", "ogv"].contains(ext)
        else { throw DownloadFailure.invalidResponse }
        let file = directory.appending(path: "media." + ext)
        let info = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard info.isRegularFile == true, let bytes = info.fileSize, bytes > 0 else {
            throw DownloadFailure.invalidResponse
        }
        let name = DownloadFiles.safeName(values[1] + "." + ext)
        return Output(file: file, name: name, bytes: Int64(bytes))
    }
}
