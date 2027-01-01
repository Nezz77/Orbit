import AVFoundation
import CTinyASR

/// The matcher expects cumulative text. TinyASR revises the open sentence and appends only commits.
struct TinyASRTranscript {
    struct Event: Decodable {
        struct Word: Decodable {
            let text: String
            let join: Bool?
        }
        let type: String
        let words: [Word]?
        let open: [Word]?
        let tail: [Word]?
    }

    struct Update {
        let text: String
        let resetAfter: Bool
    }

    private var committed = [Event.Word]()
    private var previous = ""

    mutating func consume(_ data: Data) throws -> Update? {
        var partial: [Event.Word]?
        for event in try JSONDecoder().decode([Event].self, from: data) {
            switch event.type {
            case "commit":
                committed += event.words ?? []
                partial = []
            case "partial":
                partial = (event.open ?? []) + (event.tail ?? [])
            default: break // End-of-turn diagnostics carry no text.
            }
        }
        guard let partial else { return nil }
        var text = ""
        for word in committed + partial {
            if !text.isEmpty && word.join != true { text += " " }
            text += word.text
        }
        // Keep matching work bounded on long scripts. Only cut at a settled sentence boundary.
        let reset = committed.count >= 100 && partial.isEmpty
        guard reset || text != previous else { return nil }
        if reset { committed.removeAll(keepingCapacity: true) }
        previous = reset ? "" : text
        return Update(text: text, resetAfter: reset)
    }
}

/// One owner per session. Model setup runs off the main actor, then a single consumer feeds the C API.
final class TinyASRDecoder {
    private let models: OpaquePointer
    private let session: OpaquePointer
    private var converter: AVAudioConverter?
    private var transcript = TinyASRTranscript()

    static func open(pack: TinyASRPack, vocabulary: [String],
                     directory: URL = TinyASRPack.directory,
                     progress: @escaping @Sendable (Int) -> Void = { _ in }) async throws -> TinyASRDecoder {
        let detector = TinyASRPack.detector
        let total = pack.model.bytes + detector.bytes
        let vad = try await detector.load(in: directory) { progress($0 * 100 / total) }
        let asr = try await pack.model.load(in: directory) { progress(($0 + detector.bytes) * 100 / total) }
        try Task.checkCancellation()
        return try TinyASRDecoder(asr: asr, vad: vad, language: pack.language, vocabulary: vocabulary)
    }

    private init(asr: Data, vad: Data, language: String, vocabulary: [String]) throws {
        let handle = asr.withUnsafeBytes { weights in
            vad.withUnsafeBytes { detector in
                tinyasr_load(weights.bindMemory(to: UInt8.self).baseAddress, weights.count,
                             detector.bindMemory(to: UInt8.self).baseAddress, detector.count, nil, 0)
            }
        }
        guard let handle else { throw TinyASRError.load }
        tinyasr_set_threads(handle, 2)
        guard let stream = tinyasr_session_new(handle, language, nil, 4, 0, nil, 0) else {
            tinyasr_free(handle)
            throw TinyASRError.language
        }
        models = handle
        session = stream
        updateContext(vocabulary)
    }

    func updateContext(_ words: [String]) {
        tinyasr_session_set_context(session, nil, words.joined(separator: " "), nil, 0)
    }

    deinit {
        tinyasr_session_free(session)
        tinyasr_free(models)
    }

    func push(_ buffer: AVAudioPCMBuffer) throws -> TinyASRTranscript.Update? {
        if buffer.format != converter?.inputFormat {
            guard let mono = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1) else { throw TinyASRError.audio }
            converter = AVAudioConverter(from: buffer.format, to: mono)
        }
        guard let converter else { throw TinyASRError.audio }
        let frames = ceil(Double(buffer.frameLength) * 16_000 / buffer.format.sampleRate)
        guard let mono = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: AVAudioFrameCount(frames) + 128)
        else { throw TinyASRError.audio }
        var supplied = false
        let status = converter.convert(to: mono, error: nil) { _, state in
            guard !supplied else { state.pointee = .noDataNow; return nil }
            supplied = true
            state.pointee = .haveData
            return buffer
        }
        guard status != .error, let samples = mono.floatChannelData?[0] else { throw TinyASRError.audio }
        guard mono.frameLength > 0 else { return nil }
        guard let events = tinyasr_session_push(session, samples, Int(mono.frameLength)) else {
            throw TinyASRError.recognition
        }
        // The JSON pointer belongs to the session and expires at the next call.
        let count = strlen(events)
        guard count > 2 else { return nil } // Empty event array.
        return try transcript.consume(Data(bytes: events, count: count))
    }
}

/// Copy the tap's borrowed buffers into a bounded queue. Never block the audio thread on inference.
final class TinyASRInput: Sendable {
    private enum Input {
        case audio(AVAudioPCMBuffer)
        case context([String])
    }
    private let input: AsyncThrowingStream<Input, Error>.Continuation
    private let worker: Task<Void, Never>

    init(decoder: TinyASRDecoder, receive: @escaping @MainActor (Result<TinyASRTranscript.Update, Error>) -> Void) {
        let (buffers, input) = AsyncThrowingStream<Input, Error>.makeStream(bufferingPolicy: .bufferingOldest(32))
        self.input = input
        worker = Task.detached(priority: .userInitiated) {
            do {
                for try await item in buffers {
                    try Task.checkCancellation()
                    switch item {
                    case .context(let words): decoder.updateContext(words)
                    case .audio(let buffer):
                        if let update = try decoder.push(buffer) {
                            await receive(.success(update))
                        }
                    }
                }
            } catch {
                if !Task.isCancelled { await receive(.failure(error)) }
            }
        }
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        guard let copy = buffer.copy() as? AVAudioPCMBuffer else {
            input.finish(throwing: TinyASRError.audio)
            return
        }
        if case .dropped = input.yield(.audio(copy)) { input.finish(throwing: TinyASRError.audio) }
    }

    func updateContext(_ words: [String]) {
        input.yield(.context(words))
    }

    func stop() {
        worker.cancel()
        input.finish()
    }
}
