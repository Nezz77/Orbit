import AVFoundation
import Speech

/// Apple revises the current audio range before finalizing it. Treat each revision as a replacement.
struct AppleSpeechTranscript {
    private var segments: [(range: CMTimeRange, text: String)] = []

    mutating func update(range: CMTimeRange, text: String, final: Bool) -> (text: String, reset: Bool) {
        segments.removeAll { $0.range.start == range.start || $0.range.intersection(range).duration > .zero }
        if !text.isEmpty {
            let index = segments.firstIndex { $0.range.start > range.start } ?? segments.endIndex
            segments.insert((range, text), at: index)
        }
        let transcript = segments.map(\.text).joined(separator: " ")
        // A final can arrive while the next range is already visible.
        let reset = final && segments.last?.range.start == range.start
        if reset { segments.removeAll(keepingCapacity: true) }
        return (transcript, reset)
    }
}

/// Reuse installed macOS speech assets. If unavailable, PromptSpeech keeps the legacy on-device path.
final class AppleSpeechStream: Sendable {
    private let audio: AsyncThrowingStream<AVAudioPCMBuffer, Error>.Continuation
    private let analyzer: SpeechAnalyzer
    private let writer: Task<Void, Never>
    private let reader: Task<Void, Never>

    static func open(locale: Locale, vocabulary: [String],
                     receive: @escaping @MainActor (String, Bool) -> Void,
                     failed: @escaping @MainActor (Error) -> Void) async throws -> AppleSpeechStream? {
        guard let language = await DictationTranscriber.supportedLocale(equivalentTo: locale),
              await DictationTranscriber.installedLocales.contains(language) else { return nil }
        let transcriber = DictationTranscriber(locale: language, preset: .progressiveLongDictation)
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { return nil }
        let analyzer = SpeechAnalyzer(modules: [transcriber],
                                      options: .init(priority: .userInitiated, modelRetention: .whileInUse))
        let (samples, continuation) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingOldest(48))
        do {
            try Task.checkCancellation()
            let context = AnalysisContext()
            context.contextualStrings[.general] = vocabulary
            try await analyzer.setContext(context)
            try await analyzer.prepareToAnalyze(in: format)
            try Task.checkCancellation()
            try await analyzer.start(inputSequence: samples)
        } catch {
            await analyzer.cancelAndFinishNow()
            try Task.checkCancellation()
            return nil
        }
        return AppleSpeechStream(analyzer: analyzer, transcriber: transcriber, format: format,
                                 samples: continuation, receive: receive, failed: failed)
    }

    private init(analyzer: SpeechAnalyzer, transcriber: DictationTranscriber, format: AVAudioFormat,
                 samples: AsyncStream<AnalyzerInput>.Continuation,
                 receive: @escaping @MainActor (String, Bool) -> Void,
                 failed: @escaping @MainActor (Error) -> Void) {
        self.analyzer = analyzer
        let (buffers, audio) = AsyncThrowingStream<AVAudioPCMBuffer, Error>.makeStream(bufferingPolicy: .bufferingOldest(32))
        self.audio = audio
        writer = Task.detached(priority: .userInitiated) {
            defer { samples.finish() }
            var converter = SpeechAudioConverter()
            do {
                for try await buffer in buffers {
                    try Task.checkCancellation()
                    guard let output = try converter.convert(buffer, to: format) else { continue }
                    if case .dropped = samples.yield(AnalyzerInput(buffer: output)) { throw PromptError.speechUnavailable }
                }
            } catch {
                if !Task.isCancelled { await failed(error) }
            }
        }
        reader = Task.detached(priority: .userInitiated) {
            var transcript = AppleSpeechTranscript()
            do {
                for try await result in transcriber.results {
                    try Task.checkCancellation()
                    let update = transcript.update(range: result.range, text: String(result.text.characters), final: result.isFinal)
                    await receive(update.text, update.reset)
                }
            } catch {
                if !Task.isCancelled { await failed(error) }
            }
        }
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        guard let copy = buffer.copy() as? AVAudioPCMBuffer else {
            audio.finish(throwing: PromptError.noAudioInput)
            return
        }
        if case .dropped = audio.yield(copy) { audio.finish(throwing: PromptError.speechUnavailable) }
    }

    func stop() {
        reader.cancel()
        writer.cancel()
        audio.finish()
        Task { [analyzer] in await analyzer.cancelAndFinishNow() }
    }
}
