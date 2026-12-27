// Swift port of the HTTP path in Prism 1.2.7, segmented/{supervisor,worker}.rs.
// Copyright (c) 2026 Jan Sechovec and Prism contributors. See Resources/Licenses/Prism.txt.
import Foundation

/// Each file has an independent worker pool. A serial delegate queue owns all mutable
/// state and disk writes. Network requests run concurrently outside the main actor.
final class PrismTransfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    enum Event: Sendable {
        case progress(name: String, bytes: Int64, total: Int64?, speed: Int64, connections: Int)
        case completed(name: String, bytes: Int64)
        case paused
        case failed(String)
        case singleStream
        case video
    }

    private static let minRequest: Int64 = 4 << 20
    private static let maxRequest: Int64 = 16 << 20
    private enum Mode { case probe, verify, ranged, stream }

    private final class Worker {
        let task: URLSessionDataTask
        let segment: Int
        let start: Int64
        var cursor: Int64
        var end: Int64
        let began = ProcessInfo.processInfo.systemUptime
        private var sampledAt: TimeInterval
        private var sampledCursor: Int64
        private(set) var rate: Double = 0

        init(task: URLSessionDataTask, segment: Int, range: Range<Int64>) {
            self.task = task
            self.segment = segment
            start = range.lowerBound
            cursor = start
            end = range.upperBound
            sampledAt = began
            sampledCursor = start
        }

        func sample(at now: TimeInterval) {
            let elapsed = now - sampledAt
            guard elapsed > 0 else { return }
            let current = Double(cursor - sampledCursor) / elapsed
            rate = sampledAt == began ? current : (current + rate) / 2
            sampledAt = now
            sampledCursor = cursor
        }
    }

    private let source: URL
    private let files: PrismFiles
    private let timeout: TimeInterval
    private let queue = OperationQueue()
    private let notify: @MainActor @Sendable (Event) -> Void
    private var session: URLSession!
    private var file: FileHandle?
    private var mode = Mode.probe
    private var table = PrismSegmentTable(size: 0)
    private var workers: [Int: Worker] = [:]
    private var monitor: DispatchSourceTimer?
    private var peakRates: [Int: Double] = [:]
    private var raced: Set<Int> = []
    private var name = ""
    private var total: Int64?
    private var validator: String?
    private var overlap = Data()
    private var cap: Int
    private var ramp: Int
    private var requestSize = minRequest
    private var failures = 0
    private var backoff = false
    private var rateLimited = false
    private var stopped = false
    private var lastSample = ProcessInfo.processInfo.systemUptime
    private var lastBytes: Int64 = 0
    private var lastCheckpoint = ProcessInfo.processInfo.systemUptime
    private var checkpointBytes: Int64 = 0
    private var speed: Double = 0

    init(source: URL, files: PrismFiles, connections: Int, timeout: Int,
         notify: @escaping @MainActor @Sendable (Event) -> Void) {
        self.source = source
        self.files = files
        self.timeout = TimeInterval(timeout)
        self.notify = notify
        cap = max(1, min(32, connections))
        ramp = min(4, cap)
        super.init()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .utility
        queue.name = "Orbit.Prism"
    }

    func start() {
        queue.addOperation { [self] in
            guard !stopped else { return }
            let config = URLSessionConfiguration.ephemeral
            config.httpMaximumConnectionsPerHost = cap
            config.httpShouldSetCookies = false
            config.httpCookieStorage = nil
            config.urlCredentialStorage = nil
            config.urlCache = nil
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            session = URLSession(configuration: config, delegate: self, delegateQueue: queue)
            do {
                if let (saved, restored) = files.restore(source: source) {
                    let handle = try files.open(resume: true)
                    file = handle
                    table = restored
                    name = saved.name
                    total = saved.total
                    validator = saved.validator
                    lastBytes = restored.written
                    checkpointBytes = restored.written
                    startMonitor()
                    if validator == nil {
                        // Prism rechecks up to 64 KiB on disk when If-Range isn't available.
                        guard let s = restored.segments.max(by: { $0.pos - $0.start < $1.pos - $1.start }) else {
                            throw DownloadFailure.invalidResponse
                        }
                        let lower = max(s.start, s.pos - 65536)
                        try handle.seek(toOffset: UInt64(lower))
                        overlap = try handle.read(upToCount: Int(s.pos - lower)) ?? Data()
                        guard overlap.count == s.pos - lower else { throw DownloadFailure.invalidResponse }
                        mode = .verify
                        launch(segment: 0, range: lower..<s.pos)
                    } else {
                        mode = .ranged
                        fillPool()
                    }
                } else {
                    // The first GET is also worker zero. No separate HEAD or test download.
                    launch(segment: 0, range: 0..<Self.minRequest)
                }
            } catch { finish(.failed(error.localizedDescription)) }
        }
    }

    func pause(completion: (@Sendable () -> Void)? = nil) {
        queue.addOperation { [self] in
            finish(.paused)
            completion?()
        }
    }

    private func launch(segment: Int, range: Range<Int64>) {
        var request = URLRequest(url: source, timeoutInterval: timeout)
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        request.setValue("bytes=\(range.lowerBound)-\(range.upperBound - 1)", forHTTPHeaderField: "Range")
        if let validator { request.setValue(validator, forHTTPHeaderField: "If-Range") }
        let task = session.dataTask(with: request)
        workers[task.taskIdentifier] = Worker(task: task, segment: segment, range: range)
        task.resume()
    }

    private func fillPool() {
        guard mode == .ranged, !stopped, !backoff else { return }
        var assignments: [Int] = []
        while workers.count + assignments.count < ramp, let index = table.acquire() {
            assignments.append(index)
        }
        for index in assignments {
            launch(segment: index, range: table.request(index, limit: rateLimited ? Int64.max : requestSize))
        }
    }

    // The supervisor keeps sampling even when the only remaining socket stalls.
    private func startMonitor() {
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now() + .milliseconds(250), repeating: .milliseconds(250))
        timer.setEventHandler { [weak self] in
            self?.queue.addOperation { [weak self] in self?.tick() }
        }
        monitor = timer
        timer.resume()
    }

    private func tick() {
        guard !stopped else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if mode == .ranged {
            for worker in workers.values {
                worker.sample(at: now)
                peakRates[worker.segment] = max(peakRates[worker.segment] ?? 0, worker.rate)
            }
            raceSlowTail(at: now)
            if now - lastCheckpoint >= 2 {
                do { try checkpoint() } catch { return finish(.failed(error.localizedDescription)) }
            }
        }
        report()
    }

    /// Prism's final work-stealing step. Only race an unsplittable tail when a
    /// spare worker can beat the current one by at least 4x and save several seconds.
    private func raceSlowTail(at now: TimeInterval) {
        guard !rateLimited, !backoff, workers.count < ramp else { return }
        let peaks = peakRates.values.filter { $0 > 0 }.sorted()
        guard !peaks.isEmpty else { return }
        let typical = peaks[peaks.count / 2]
        var slowest: Worker?
        var longest = 3.0
        for worker in workers.values where now - worker.began >= 0.75 && !raced.contains(worker.segment) {
            let s = table.segments[worker.segment]
            guard s.remaining > 0, s.remaining < 2 * PrismSegmentTable.minSplit, worker.rate * 4 < typical else { continue }
            let eta = Double(s.remaining) / max(worker.rate, 1)
            if eta > longest {
                slowest = worker
                longest = eta
            }
        }
        guard let index = slowest?.segment else { return }
        let s = table.segments[index]
        raced.insert(index)
        launch(segment: index, range: s.pos..<s.end)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        guard !stopped, let url = request.url, DownloadFiles.validatedURL(url.absoluteString) != nil else {
            completionHandler(nil)
            return
        }
        var redirected = request
        for header in ["Range", "If-Range", "Accept-Encoding"] {
            redirected.setValue(task.originalRequest?.value(forHTTPHeaderField: header), forHTTPHeaderField: header)
        }
        completionHandler(redirected)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        guard !stopped, let worker = workers[dataTask.taskIdentifier],
              let http = response as? HTTPURLResponse else { return completionHandler(.cancel) }
        let status = http.statusCode
        let transient = [408, 429, 500, 502, 503, 504].contains(status)
        let refusedExtraConnection = mode == .ranged && status == 403 && cap > 1
        if ((mode == .ranged || mode == .probe) && transient) || refusedExtraConnection {
            completionHandler(.cancel)
            let delay = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
            retry(worker, error: DownloadFailure.httpStatus(status), delay: delay, limited: [403, 429, 503].contains(status))
            return
        }
        guard status == 206 || (mode == .probe && status == 200) else {
            // A changed entity, rejected Range, or ignored If-Range must never be spliced in.
            completionHandler(.cancel)
            finish(.singleStream)
            return
        }
        if VideoDownload.needsExtraction(http, source: source) {
            completionHandler(.cancel)
            finish(.video)
            return
        }
        do {
            if status == 200 {
                mode = .stream
                let expected = http.expectedContentLength
                let encoding = http.value(forHTTPHeaderField: "Content-Encoding")?.lowercased() ?? "identity"
                total = expected >= 0 && encoding == "identity" ? expected : nil
                worker.end = total ?? Int64.max
                table = PrismSegmentTable(size: worker.end)
            } else {
                guard let part = PrismHTTPRange(http, requested: worker.start..<worker.end),
                      total == nil || part.total == total,
                      validator == nil || validator == PrismHTTPRange.validator(http) else {
                    completionHandler(.cancel)
                    finish(.singleStream)
                    return
                }
                worker.end = part.bytes.upperBound
                if mode == .probe {
                    total = part.total
                    validator = PrismHTTPRange.validator(http)
                    mode = .ranged
                    table = PrismSegmentTable(size: part.total)
                    _ = table.acquire()
                    _ = table.request(0, limit: worker.end)
                }
            }
            if file == nil {
                name = DownloadFiles.filename(for: http, source: source)
                file = try files.open(resume: false)
                startMonitor()
                fillPool()
                report()
            }
            completionHandler(.allow)
        } catch {
            completionHandler(.cancel)
            finish(.failed(error.localizedDescription))
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard !stopped, let worker = workers[dataTask.taskIdentifier], let file else { return }
        guard data.count <= worker.end - worker.cursor else { return finish(.singleStream) }
        if mode == .verify {
            let offset = Int(worker.cursor - worker.start)
            guard data.elementsEqual(overlap[offset..<(offset + data.count)]) else { return finish(.singleStream) }
            worker.cursor += Int64(data.count)
            return
        }
        do {
            let index = worker.segment
            let s = table.segments[index]
            // Clip at a newly split boundary. A racing peer may already have
            // written a prefix of this chunk. Count and write each byte only once.
            let end = min(worker.cursor + Int64(data.count), s.end)
            if end > s.pos {
                let slice = Int(s.pos - worker.cursor)..<Int(end - worker.cursor)
                try PrismFiles.write(data, slice: slice, at: s.pos, into: file)
                table.advance(index, bytes: end - s.pos)
            }
            worker.cursor = end
            if mode == .ranged && ramp < cap && workers.values.allSatisfy({ $0.cursor > $0.start }) {
                ramp = cap
                fillPool()
            }
            if worker.cursor >= table.segments[index].end && worker.cursor < worker.end {
                retire(worker)
                worker.task.cancel()
                fillPool()
            }
            if workers.isEmpty && table.written == total { try complete() }
        } catch { finish(.failed(error.localizedDescription)) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard !stopped, let worker = workers[task.taskIdentifier] else { return }
        if let error {
            switch mode {
            case .ranged where worker.cursor < worker.end:
                retry(worker, error: error)
            case .stream, .ranged:
                // The original single-stream path can restart from zero and
                // preserve URLSession resume data if the failure repeats.
                finish(.singleStream)
            case .verify, .probe:
                finish(.failed(error.localizedDescription))
            }
            return
        }
        guard worker.cursor == worker.end || (mode == .stream && total == nil) else {
            finish(.singleStream)
            return
        }
        if mode == .verify {
            guard worker.cursor - worker.start == overlap.count else { return finish(.singleStream) }
            workers.removeValue(forKey: task.taskIdentifier)
            overlap.removeAll()
            mode = .ranged
            fillPool()
            return
        }
        retire(worker)
        failures = 0
        let elapsed = max(0.001, ProcessInfo.processInfo.systemUptime - worker.began)
        // Target approximately two seconds per bounded request, as in Prism.
        let target = 2 * Double(worker.cursor - worker.start) / elapsed
        requestSize = Int64(min(Double(Self.maxRequest), max(Double(Self.minRequest), target)))
        fillPool()
        if workers.isEmpty && (total == nil || table.written == total) {
            do { try complete() } catch { finish(.failed(error.localizedDescription)) }
        }
    }

    private func retire(_ worker: Worker) {
        workers[worker.task.taskIdentifier] = nil
        let elapsed = max(0.001, ProcessInfo.processInfo.systemUptime - worker.began)
        let rate = Double(worker.cursor - worker.start) / elapsed
        peakRates[worker.segment] = max(peakRates[worker.segment] ?? 0, rate)
        if raced.contains(worker.segment),
           let peer = workers.values.first(where: { $0.segment == worker.segment }) {
            // A surviving peer takes ownership after a failed request.
            guard table.segments[worker.segment].remaining == 0 else { return }
            workers[peer.task.taskIdentifier] = nil
            peer.task.cancel()
        }
        table.release(worker.segment)
    }

    private func retry(_ worker: Worker, error: Error, delay: Double? = nil, limited: Bool = false) {
        retire(worker)
        worker.task.cancel()
        if limited {
            rateLimited = true
            cap = max(1, min(cap - 1, workers.count))
            ramp = min(ramp, cap)
        }
        if backoff { return }
        if worker.cursor > worker.start {
            failures = 0
            fillPool()
            return
        }
        failures += 1
        guard failures <= 10 else { return finish(.failed(error.localizedDescription)) }
        backoff = true
        let bound = min(30, 0.5 * pow(2, Double(failures - 1)))
        let wait = min(60, max(0, delay ?? Double.random(in: (bound / 2)...bound)))
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + wait) { [weak self] in
            self?.queue.addOperation { [weak self] in
                guard let self, !self.stopped else { return }
                self.backoff = false
                if self.mode == .probe {
                    self.launch(segment: 0, range: 0..<Self.minRequest)
                } else {
                    self.fillPool()
                }
            }
        }
    }

    private func report() {
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = now - lastSample
        if elapsed > 0 {
            let sample = Double(table.written - lastBytes) / elapsed
            speed = speed == 0 ? sample : 0.7 * speed + 0.3 * sample
        }
        lastBytes = table.written
        lastSample = now
        send(.progress(name: name, bytes: lastBytes, total: total, speed: Int64(speed), connections: workers.count))
    }

    private func checkpoint() throws {
        lastCheckpoint = ProcessInfo.processInfo.systemUptime
        guard mode == .ranged, let total, let file, table.written > checkpointBytes, table.written < total else { return }
        try files.save(.init(source: source, name: name, total: total, validator: validator, segments: table.segments),
                       handle: file)
        checkpointBytes = table.written
    }

    private func complete() throws {
        guard let file, total == nil || total == table.written else { throw DownloadFailure.invalidResponse }
        try files.finish(file, size: table.written)
        finish(.completed(name: name, bytes: table.written))
    }

    private func finish(_ result: Event) {
        guard !stopped else { return }
        stopped = true
        monitor?.cancel()
        monitor = nil
        session?.invalidateAndCancel()
        workers.removeAll()
        var event = result
        switch result {
        case .paused, .failed:
            do { try checkpoint() } catch { event = .failed(error.localizedDescription) }
            if mode == .stream { files.discard() }
        case .singleStream, .video:
            files.discard()
        case .completed, .progress: break
        }
        try? file?.close()
        file = nil
        send(event)
    }

    private func send(_ event: Event) {
        DispatchQueue.main.async { [notify] in notify(event) }
    }
}
