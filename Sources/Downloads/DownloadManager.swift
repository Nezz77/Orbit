import AppKit
import Foundation
import Observation

enum DownloadPhase: String, Codable, Sendable {
    case queued = "Queued"
    case downloading = "Downloading"
    case pausing = "Pausing"
    case paused = "Paused"
    case finishing = "Saving"
    case completed = "Completed"
    case failed = "Failed"

    var isActive: Bool { self == .downloading || self == .pausing || self == .finishing }
}

struct DownloadItem: Identifiable, Codable, Sendable {
    let id: UUID
    let source: URL
    var folder: URL
    var name: String
    var phase: DownloadPhase = .queued
    var received: Int64 = 0
    var total: Int64?
    var savedFile: URL?
    var error: String?
    var hasResumeData = false
    var video: Bool? // Optional for queues saved before video support.

    var fraction: Double? {
        guard let total, total > 0 else { return nil }
        return min(1, max(0, Double(received) / Double(total)))
    }
}

@MainActor @Observable
final class DownloadManager {
    private(set) var items: [DownloadItem]
    private(set) var rates: [UUID: Int64] = [:]
    private(set) var connections: [UUID: Int] = [:]
    private(set) var persistenceError: String?
    var entryError: String?

    static let connectionChoices = [1, 2, 4, 8, 16, 32]
    var connectionsPerFile: Int {
        didSet { defaults.set(connectionsPerFile, forKey: "downloads.connectionsPerFile") }
    }

    var maxConcurrent: Int {
        didSet {
            defaults.set(maxConcurrent, forKey: "downloads.parallel")
            if started { schedule() }
        }
    }

    var folder: URL {
        didSet { defaults.set(folder.path, forKey: "downloads.folder") }
    }

    var soundOnComplete: Bool {
        didSet { defaults.set(soundOnComplete, forKey: "downloads.soundOnComplete") }
    }

    var autoStart: Bool {
        didSet { defaults.set(autoStart, forKey: "downloads.autoStart") }
    }

    var useCategoryFolders: Bool {
        didSet { defaults.set(useCategoryFolders, forKey: "downloads.useCategoryFolders") }
    }

    var timeoutSeconds: Int {
        didSet { defaults.set(timeoutSeconds, forKey: "downloads.timeoutSeconds") }
    }

    var removeDeletedFiles: Bool {
        didSet {
            defaults.set(removeDeletedFiles, forKey: "downloads.removeDeletedFiles")
            if removeDeletedFiles { pruneDeletedFiles() }
        }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let storage: URL
    @ObservationIgnored private var started = false
    @ObservationIgnored private var videos: [UUID: Process] = [:]
    @ObservationIgnored private var segmented: [UUID: PrismTransfer] = [:]
    @ObservationIgnored private var active: [Int: Transfer] = [:]
    @ObservationIgnored private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 60
        let delegate = DownloadDelegate(manager: self)
        return URLSession(configuration: configuration, delegate: delegate, delegateQueue: .main)
    }()

    private struct Transfer {
        let id: UUID
        let task: URLSessionDownloadTask
        let resumed: Bool
        var lastSample = ProcessInfo.processInfo.systemUptime
        var lastBytes: Int64 = 0
    }

    init(storage: URL = OrbitStorage.appSupport.appending(path: "Downloads"), defaults: UserDefaults = .standard) {
        self.storage = storage
        self.defaults = defaults
        if let path = defaults.string(forKey: "downloads.folder"), !path.isEmpty {
            folder = URL(fileURLWithPath: path, isDirectory: true)
        } else {
            folder = URL.downloadsDirectory
        }
        maxConcurrent = min(5, max(1, defaults.object(forKey: "downloads.parallel") as? Int ?? 3))
        let connections = defaults.integer(forKey: "downloads.connectionsPerFile")
        connectionsPerFile = Self.connectionChoices.contains(connections) ? connections : 8
        soundOnComplete = defaults.object(forKey: "downloads.soundOnComplete") as? Bool ?? true
        autoStart = defaults.object(forKey: "downloads.autoStart") as? Bool ?? true
        useCategoryFolders = defaults.bool(forKey: "downloads.useCategoryFolders")
        timeoutSeconds = defaults.object(forKey: "downloads.timeoutSeconds") as? Int ?? 60
        removeDeletedFiles = defaults.bool(forKey: "downloads.removeDeletedFiles")
        let state = storage.appending(path: "Queue.json")
        do {
            items = try JSONDecoder().decode([DownloadItem].self, from: Data(contentsOf: state))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            items = []
        } catch {
            items = []
            persistenceError = "The saved download queue couldn’t be read. \(error.localizedDescription)"
            // Keep the unreadable history available if the queue is written again.
            let snapshot = storage.appending(path: "Queue-unreadable-\(UUID().uuidString).json")
            try? FileManager.default.moveItem(at: state, to: snapshot)
        }

        for index in items.indices {
            if items[index].phase.isActive {
                items[index].phase = .paused
            }
            if items[index].phase == .paused || items[index].phase == .failed {
                items[index].hasResumeData = FileManager.default.fileExists(
                    atPath: storage.appending(path: items[index].id.uuidString + (items[index].video == true ? ".video" : ".resume")).path
                )
                if items[index].video != true && !items[index].hasResumeData { restoreSegments(index) }
            }
        }
    }

    var activeCount: Int { items.filter { $0.phase.isActive }.count }
    var currentTransfer: DownloadItem? { items.first { $0.phase == .downloading } }

    func start() {
        guard !started else { return }
        started = true
        if removeDeletedFiles { pruneDeletedFiles() }
        schedule()
    }

    private func pruneDeletedFiles() {
        let before = items.count
        items.removeAll { item in
            item.phase == .completed &&
            item.savedFile.map { !FileManager.default.fileExists(atPath: $0.path) } == true
        }
        if items.count != before { persist() }
    }

    private func destinationFolder(for filename: String) -> URL {
        guard useCategoryFolders else { return folder }
        let ext = (filename as NSString).pathExtension.lowercased()
        let subfolder: String
        switch ext {
        case "jpg", "jpeg", "png", "gif", "webp", "heic", "svg": subfolder = "Images"
        case "mp4", "mov", "mkv", "avi", "webm": subfolder = "Videos"
        case "mp3", "wav", "flac", "aac", "m4a": subfolder = "Audio"
        case "zip", "tar", "gz", "7z", "rar", "xz": subfolder = "Archives"
        case "dmg", "pkg", "iso", "app": subfolder = "Installers"
        case "pdf", "doc", "docx", "txt", "md", "csv", "xlsx": subfolder = "Documents"
        default: return folder
        }
        let target = folder.appending(path: subfolder, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        return target
    }

    @discardableResult
    func add(_ text: String, asVideo: Bool = false) -> Bool {
        guard let source = DownloadFiles.validatedURL(text) else {
            entryError = DownloadFailure.invalidLink.localizedDescription
            return false
        }
        if items.contains(where: { $0.source == source && ($0.phase.isActive || $0.phase == .queued || $0.phase == .paused) }) {
            entryError = DownloadFailure.duplicate.localizedDescription
            return false
        }
        entryError = nil
        let initialName = DownloadFiles.filename(for: nil, source: source)
        let video = asVideo || VideoDownload.recognizes(source)
        var item = DownloadItem(id: UUID(), source: source, folder: destinationFolder(for: video ? "video.mp4" : initialName),
                                name: video ? source.host ?? initialName : initialName, video: video)
        if !autoStart { item.phase = .paused }
        items.insert(item, at: 0)
        persist()
        if started && autoStart { schedule() }
        return true
    }

    func pause(_ id: UUID) {
        guard let index = index(for: id) else { return }
        if items[index].phase == .queued {
            items[index].phase = .paused
            persist()
            return
        }
        if let transfer = segmented[id], items[index].phase == .downloading {
            items[index].phase = .pausing
            rates[id] = nil
            transfer.pause()
            persist()
            return
        }
        if let process = videos[id], items[index].phase == .downloading {
            items[index].phase = .pausing
            rates.removeValue(forKey: id)
            if process.isRunning { process.interrupt() }
            persist()
            return
        }
        guard items[index].phase == .downloading,
              let transfer = active.values.first(where: { $0.id == id }) else { return }

        items[index].phase = .pausing
        rates.removeValue(forKey: id)
        persist()
        let taskID = transfer.task.taskIdentifier
        transfer.task.cancel { [weak self] data in
            DispatchQueue.main.async {
                self?.finishPausing(taskID: taskID, data: data)
            }
        }
    }

    func resume(_ id: UUID, in folder: URL? = nil) {
        guard let index = index(for: id), [.paused, .failed].contains(items[index].phase) else { return }
        if let folder { items[index].folder = folder }
        items[index].phase = .queued
        items[index].error = nil
        persist()
        if started { schedule() }
    }

    func pauseAll() {
        for item in items where item.phase == .downloading || item.phase == .queued {
            pause(item.id)
        }
    }

    func resumeAll() {
        for item in items where item.phase == .paused {
            resume(item.id)
        }
    }

    func retryFailed() {
        for item in items where item.phase == .failed {
            resume(item.id)
        }
    }

    func clearCompleted() {
        let completedIDs = items.filter { $0.phase == .completed }.map(\.id)
        for id in completedIDs {
            remove(id)
        }
    }

    func remove(_ id: UUID) {
        guard let index = index(for: id), !items[index].phase.isActive else { return }
        items.remove(at: index)
        try? FileManager.default.removeItem(at: videoFolder(id))
        PrismFiles(storage: storage, id: id).discard()
        clearCheckpoint(id)
        if FileManager.default.fileExists(atPath: stagedFile(id).path) {
            // This file is private transfer staging. Completed downloads live in the chosen folder.
            try? FileManager.default.removeItem(at: stagedFile(id))
        }
        persist()
    }

    private func schedule() {
        var availableSlots = maxConcurrent - activeCount
        guard started, availableSlots > 0 else { return }

        // Rows show newest first, while transfers start in the order they were queued.
        for index in items.indices.reversed() where items[index].phase == .queued {
            guard availableSlots > 0 else { break }
            launch(index)
            if items[index].phase.isActive {
                availableSlots -= 1
            }
        }
    }

    private func launch(_ index: Int) {
        let item = items[index]
        if let values = try? stagedFile(item.id).resourceValues(forKeys: [.fileSizeKey]), let size = values.fileSize {
            completeStaged(item, bytes: Int64(size), taskID: nil)
            return
        }
        guard (try? item.folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
            items[index].phase = .failed
            items[index].error = DownloadFailure.missingFolder.localizedDescription
            persist()
            return
        }

        if item.video == true || VideoDownload.recognizes(item.source) {
            launchVideo(index)
            return
        }
        let resume = try? Data(contentsOf: checkpoint(item.id))
        // Existing URLSession checkpoints still belong to the original download task.
        if let resume, !resume.isEmpty {
            launchSingle(index, resume: resume)
        } else if connectionsPerFile > 1 || item.hasResumeData {
            let id = item.id
            let transfer = PrismTransfer(source: item.source, files: PrismFiles(storage: storage, id: id),
                                         connections: connectionsPerFile, timeout: timeoutSeconds) { [weak self] event in
                self?.receive(event, for: id)
            }
            segmented[id] = transfer
            items[index].phase = .downloading
            persist()
            transfer.start()
        } else {
            launchSingle(index)
        }
    }

    private func restoreSegments(_ index: Int) {
        let item = items[index]
        let files = PrismFiles(storage: storage, id: item.id)
        guard let (saved, table) = files.restore(source: item.source) else { return }
        items[index].name = saved.name
        items[index].total = saved.total
        items[index].received = table.written
        items[index].hasResumeData = true
    }

    private func receive(_ event: PrismTransfer.Event, for id: UUID) {
        guard segmented[id] != nil, let index = index(for: id) else { return }
        if case let .progress(name, bytes, total, speed, count) = event {
            guard items[index].phase == .downloading else { return }
            items[index].name = name
            items[index].received = bytes
            items[index].total = total
            rates[id] = speed
            connections[id] = count
            return
        }
        segmented[id] = nil
        connections[id] = nil
        rates[id] = nil
        items[index].hasResumeData = false
        let pausing = items[index].phase == .pausing
        switch event {
        case .completed(let name, let bytes):
            items[index].name = name
            completeStaged(items[index], bytes: bytes, taskID: nil)
        case .singleStream where !pausing:
            launchSingle(index)
        case .video where !pausing:
            switchToVideo(index)
        case .progress: break
        default:
            if case let .failed(message) = event {
                items[index].phase = .failed
                items[index].error = message
            } else {
                items[index].phase = .paused
            }
            restoreSegments(index)
            persist()
            schedule()
        }
    }

    private func launchSingle(_ index: Int, resume: Data? = nil) {
        let item = items[index]
        let task: URLSessionDownloadTask
        if let resume, !resume.isEmpty {
            task = session.downloadTask(withResumeData: resume)
        } else {
            items[index].received = 0
            items[index].total = nil
            var request = URLRequest(url: item.source)
            request.timeoutInterval = TimeInterval(timeoutSeconds)
            task = session.downloadTask(with: request)
        }
        items[index].phase = .downloading
        active[task.taskIdentifier] = Transfer(
            id: item.id, task: task, resumed: resume?.isEmpty == false, lastBytes: items[index].received
        )
        persist()
        task.resume()
    }

    private func videoFolder(_ id: UUID) -> URL { storage.appending(path: id.uuidString + ".video") }

    func prepareForTermination() {
        started = false
        for process in videos.values where process.isRunning { process.interrupt() }
        // macOS is about to stop the main run loop. Flush each writer on its
        // own queue, with a bounded wait in case a storage device is unresponsive.
        let group = DispatchGroup()
        for transfer in segmented.values {
            group.enter()
            transfer.pause { group.leave() }
        }
        _ = group.wait(timeout: .now() + 1)
    }

    private func switchToVideo(_ index: Int) {
        if useCategoryFolders && items[index].folder == folder {
            items[index].folder = destinationFolder(for: "video.mp4")
        }
        launchVideo(index)
    }

    private func launchVideo(_ index: Int) {
        let item = items[index]
        let id = item.id
        let directory = videoFolder(id)
        let process = Process()
        videos[id] = process
        items[index].video = true
        items[index].phase = .downloading
        items[index].received = 0
        items[index].total = nil
        rates.removeValue(forKey: id)
        persist()
        Task {
            do {
                guard let current = self.index(for: id), items[current].phase != .pausing else { throw CancellationError() }
                let output = try await VideoDownload.run(process, source: item.source, directory: directory,
                                                         timeout: timeoutSeconds) { bytes, total, speed in
                    guard let row = self.index(for: id), self.items[row].phase == .downloading else { return }
                    self.items[row].received = bytes
                    self.items[row].total = total
                    self.rates[id] = speed
                }
                videos[id] = nil
                guard let row = self.index(for: id) else { return }
                try FileManager.default.moveItem(at: output.file, to: stagedFile(id))
                try? FileManager.default.removeItem(at: directory)
                items[row].name = output.name
                completeStaged(items[row], bytes: output.bytes, taskID: nil)
            } catch {
                videos[id] = nil
                rates[id] = nil
                guard let row = self.index(for: id) else { return }
                let paused = items[row].phase == .pausing
                items[row].phase = paused ? .paused : .failed
                items[row].error = paused ? nil : error.localizedDescription
                items[row].hasResumeData = FileManager.default.fileExists(atPath: directory.path)
                persist()
                schedule()
            }
        }
    }

    fileprivate func didWrite(task: URLSessionDownloadTask, received: Int64, expected: Int64) {
        let taskID = task.taskIdentifier
        guard var transfer = active[taskID], let index = index(for: transfer.id), items[index].phase == .downloading else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = now - transfer.lastSample
        guard elapsed >= 0.20 || items[index].received == 0 else { return }
        if elapsed >= 0.20 {
            rates[transfer.id] = Int64(Double(max(0, received - transfer.lastBytes)) / elapsed)
            transfer.lastSample = now
            transfer.lastBytes = received
            active[taskID] = transfer
        }
        items[index].received = received
        if expected > 0 { items[index].total = expected }
        if items[index].name.hasPrefix("download"), let response = task.response {
            items[index].name = DownloadFiles.filename(for: response, source: items[index].source)
        }
    }

    fileprivate func finished(task: URLSessionDownloadTask, at temporaryFile: URL) {
        let taskID = task.taskIdentifier
        guard let transfer = active[taskID], let index = index(for: transfer.id) else { return }

        do {
            guard let response = task.response as? HTTPURLResponse else { throw DownloadFailure.invalidResponse }
            guard (200..<300).contains(response.statusCode) else { throw DownloadFailure.httpStatus(response.statusCode) }
            guard response.statusCode != 206 || transfer.resumed else { throw DownloadFailure.invalidResponse }

            if VideoDownload.needsExtraction(response, source: items[index].source) {
                active[taskID] = nil
                clearCheckpoint(transfer.id)
                switchToVideo(index)
                return
            }

            let stage = stagedFile(transfer.id)
            try FileManager.default.createDirectory(at: storage, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: temporaryFile, to: stage)
            items[index].name = DownloadFiles.filename(for: response, source: items[index].source)
            let bytes = (try? stage.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? items[index].received
            completeStaged(items[index], bytes: bytes, taskID: taskID)
        } catch {
            fail(taskID: taskID, with: error)
        }
    }

    private func completeStaged(_ item: DownloadItem, bytes: Int64, taskID: Int?) {
        guard let index = index(for: item.id) else { return }
        let stage = stagedFile(item.id)
        items[index].received = bytes
        items[index].total = bytes
        items[index].phase = .finishing
        rates.removeValue(forKey: item.id)
        persist()
        Task {
            let outcome = await Task.detached(priority: .utility) {
                Result { try DownloadFiles.move(stage, to: item.folder, filename: item.name) }
            }.value
            if let taskID { active.removeValue(forKey: taskID) }
            guard let index = self.index(for: item.id) else { return }
            switch outcome {
            case .success(let file):
                items[index].phase = .completed
                items[index].name = file.lastPathComponent
                items[index].savedFile = file
                items[index].hasResumeData = false
                clearCheckpoint(item.id)
                if soundOnComplete { NSSound(named: "Glass")?.play() }
            case .failure(let error):
                items[index].phase = .failed
                items[index].error = error.localizedDescription
            }
            persist()
            schedule()
        }
    }

    fileprivate func completed(task: URLSessionTask, with error: Error?) {
        let taskID = task.taskIdentifier
        guard let transfer = active[taskID], let index = index(for: transfer.id),
              items[index].phase == .downloading else { return }
        guard let error else {
            fail(taskID: taskID, with: DownloadFailure.invalidResponse)
            return
        }
        let checkpoint = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        fail(taskID: taskID, with: error, resumeData: checkpoint)
    }

    private func finishPausing(taskID: Int, data: Data?) {
        guard let transfer = active[taskID], let index = index(for: transfer.id),
              items[index].phase == .pausing else { return }
        active.removeValue(forKey: taskID)
        items[index].hasResumeData = saveCheckpoint(transfer.id, data: data)
        items[index].phase = .paused
        persist()
        schedule()
    }

    private func fail(taskID: Int, with error: Error, resumeData: Data? = nil) {
        guard let transfer = active.removeValue(forKey: taskID), let index = index(for: transfer.id) else { return }
        rates.removeValue(forKey: transfer.id)
        items[index].hasResumeData = saveCheckpoint(transfer.id, data: resumeData)
        items[index].phase = .failed
        items[index].error = error.localizedDescription
        persist()
        schedule()
    }

    private func index(for id: UUID) -> Int? { items.firstIndex { $0.id == id } }

    private func checkpoint(_ id: UUID) -> URL { storage.appending(path: id.uuidString + ".resume") }
    private func stagedFile(_ id: UUID) -> URL { storage.appending(path: id.uuidString + ".staging") }

    private func saveCheckpoint(_ id: UUID, data: Data?) -> Bool {
        guard let data, !data.isEmpty else {
            clearCheckpoint(id)
            return false
        }
        do {
            try OrbitStorage.write(data, to: checkpoint(id))
            return true
        } catch {
            clearCheckpoint(id)
            return false
        }
    }

    private func clearCheckpoint(_ id: UUID) {
        try? FileManager.default.removeItem(at: checkpoint(id))
    }

    private func persist() {
        do {
            try OrbitStorage.write(JSONEncoder().encode(items), to: storage.appending(path: "Queue.json"))
        } catch {
            persistenceError = "The download queue couldn’t be saved. \(error.localizedDescription)"
        }
    }
}

private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    weak var manager: DownloadManager?

    init(manager: DownloadManager) {
        self.manager = manager
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        MainActor.assumeIsolated {
            manager?.didWrite(task: downloadTask, received: totalBytesWritten, expected: totalBytesExpectedToWrite)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        MainActor.assumeIsolated {
            manager?.finished(task: downloadTask, at: location)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        MainActor.assumeIsolated {
            manager?.completed(task: task, with: error)
        }
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        let scheme = request.url?.scheme?.lowercased()
        if scheme == "http" || scheme == "https" { completionHandler(request) }
        else { completionHandler(nil) }
    }
}
