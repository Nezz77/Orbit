import AVFoundation
import Speech

enum PromptSpeechEngine: String, CaseIterable {
    case apple = "Apple Speech"
    case tinyASR = "Telegram TinyASR"
}

@MainActor
protocol PromptSpeechInput: AnyObject {
    func start(
        tracksWords: Bool,
        engine: PromptSpeechEngine,
        locale: Locale,
        vocabulary: [String],
        downloadProgress: @escaping @MainActor (Int) -> Void,
        receiveLevel: @escaping (Double) -> Void,
        receiveWords: @escaping (String) -> Void,
        recognitionReset: @escaping () -> Void,
        failed: @escaping (Error) -> Void
    ) async throws
    func updateContext(_ words: [String])
    func stop()
}

@MainActor
final class PromptSpeech: PromptSpeechInput {
    private var audioEngine: AVAudioEngine?
    private var recognizer: SFSpeechRecognizer?
    private var task: SFSpeechRecognitionTask?
    private let input = RecognitionInput()
    private var tinyInput: TinyASRInput?
    private var appleInput: AppleSpeechStream?
    private var audioRun = UUID()
    private var recognitionRun = UUID()

    func start(
        tracksWords: Bool,
        engine selection: PromptSpeechEngine,
        locale: Locale,
        vocabulary: [String],
        downloadProgress: @escaping @MainActor (Int) -> Void,
        receiveLevel: @escaping (Double) -> Void,
        receiveWords: @escaping (String) -> Void,
        recognitionReset: @escaping () -> Void,
        failed: @escaping (Error) -> Void
    ) async throws {
        let useTinyASR = tracksWords && selection == .tinyASR
        let pack = useTinyASR ? TinyASRPack(locale: locale) : nil
        if useTinyASR && pack == nil { throw TinyASRError.language }
        let microphone = await AVCaptureDevice.requestAccess(for: .audio)
        try Task.checkCancellation()
        guard microphone else { throw PromptError.microphonePermission }

        if tracksWords && !useTinyASR {
            let permission = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
            try Task.checkCancellation()
            guard permission == .authorized else { throw PromptError.speechPermission }
        }

        stop()
        let run = audioRun
        let decoder: TinyASRDecoder?
        if let pack {
            decoder = try await TinyASRDecoder.open(pack: pack, vocabulary: vocabulary) { [weak self] percent in
                Task { @MainActor in
                    guard self?.audioRun == run else { return }
                    downloadProgress(percent)
                }
            }
            try Task.checkCancellation()
            guard audioRun == run else { throw CancellationError() }
        } else {
            decoder = nil
        }
        let engine = AVAudioEngine()
        let node = engine.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else { throw PromptError.noAudioInput }

        if let decoder {
            tinyInput = TinyASRInput(decoder: decoder) { [weak self] result in
                guard self?.audioRun == run else { return }
                switch result {
                case .success(let update):
                    receiveWords(update.text)
                    if update.resetAfter, self?.audioRun == run { recognitionReset() }
                case .failure(let error):
                    failed(error)
                }
            }
        } else if tracksWords {
            let live = try await AppleSpeechStream.open(locale: locale, vocabulary: vocabulary) { [weak self] words, final in
                guard self?.audioRun == run else { return }
                receiveWords(words)
                if final, self?.audioRun == run { recognitionReset() }
            } failed: { [weak self] error in
                guard self?.audioRun == run else { return }
                failed(error)
            }
            guard !Task.isCancelled, audioRun == run else {
                live?.stop()
                throw CancellationError()
            }
            if let live {
                appleInput = live
            } else {
                guard let value = SFSpeechRecognizer(locale: locale), value.isAvailable, value.supportsOnDeviceRecognition
                else { throw PromptError.speechUnavailable }
                recognizer = value
                beginRecognition(
                    using: value, vocabulary: vocabulary, receiveWords: receiveWords, recognitionReset: recognitionReset, failed: failed
                )
            }
        }

        let stream = input
        let tinyStream = tinyInput
        let appleStream = appleInput
        let frames: AVAudioFrameCount = tracksWords ? 512 : 1024
        node.installTap(onBus: 0, bufferSize: frames, format: nil) { [weak self] buffer, _ in
            if let tinyStream {
                tinyStream.append(buffer)
            } else if let appleStream {
                appleStream.append(buffer)
            } else if tracksWords {
                stream.append(buffer)
            } else if let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 {
                let count = Int(buffer.frameLength)
                var sum: Float = 0
                for index in 0..<count { sum += channel[index] * channel[index] }
                let level = Double(sqrt(sum / Float(count)))
                DispatchQueue.main.async {
                    guard self?.audioRun == run else { return }
                    receiveLevel(level)
                }
            }
        }

        audioEngine = engine
        engine.prepare()
        do {
            try engine.start()
        } catch {
            stop()
            throw error
        }
    }

    func updateContext(_ words: [String]) {
        tinyInput?.updateContext(words)
    }

    func stop() {
        audioRun = UUID()
        recognitionRun = UUID()
        if let engine = audioEngine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        audioEngine = nil
        tinyInput?.stop()
        tinyInput = nil
        appleInput?.stop()
        appleInput = nil
        input.replace(with: nil)
        task?.cancel()
        task = nil
        recognizer = nil
    }

    private func beginRecognition(
        using recognizer: SFSpeechRecognizer,
        vocabulary: [String],
        receiveWords: @escaping (String) -> Void,
        recognitionReset: @escaping () -> Void,
        failed: @escaping (Error) -> Void
    ) {
        let id = UUID()
        recognitionRun = id
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.contextualStrings = vocabulary
        request.taskHint = .dictation
        input.replace(with: request)
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let words = result?.bestTranscription.formattedString
            let final = result?.isFinal ?? false
            DispatchQueue.main.async {
                guard let self, self.recognitionRun == id else { return }
                if let words { receiveWords(words) }
                guard self.recognitionRun == id else { return }
                if final, let recognizer = self.recognizer {
                    recognitionReset()
                    self.beginRecognition(
                        using: recognizer, vocabulary: vocabulary, receiveWords: receiveWords, recognitionReset: recognitionReset, failed: failed
                    )
                } else if let error {
                    failed(error)
                }
            }
        }
    }
}

private final class RecognitionInput: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?

    func replace(with next: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock()
        let previous = request
        request = next
        lock.unlock()
        previous?.endAudio()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        request?.append(buffer)
    }
}
