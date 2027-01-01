import AVFoundation
import CTinyASR

@main struct TinyASRTests {
    static func main() async throws {
        precondition(tinyasr_version() == 10)
        let resources = URL(filePath: ProcessInfo.processInfo.environment["ORBIT_TEST_MODELS"] ?? "Resources/TinyASR", directoryHint: .isDirectory)
        let en = TinyASRPack(locale: Locale(identifier: "en-GB"), resources: resources)!
        precondition(en.model.name == TinyASRPack(locale: Locale(identifier: "es-ES"))?.model.name)
        precondition(TinyASRPack(locale: Locale(identifier: "si-LK"))?.model.name == "gu-bn-pa-si-or-as.tzf.gz")
        precondition(TinyASRPack(locale: Locale(identifier: "ta-LK"))?.language == "ta")
        precondition(TinyASRPack(locale: Locale(identifier: "xx")) == nil)
        let empty = URL.temporaryDirectory.appending(path: UUID().uuidString)
        precondition(en.downloadSize(in: empty) == 0)
        precondition(TinyASRPack(locale: Locale(identifier: "fr-FR"))?.downloadSize(in: empty) == 32_274_593)
        do {
            _ = try await en.model.load(in: empty, resources: empty)
            fatalError("Missing bundled files should never trigger an online download")
        } catch TinyASRError.bundledModel {}
        for asset in [en.model, TinyASRPack.detector] {
            let data = try Data(contentsOf: resources.appending(path: asset.name))
            precondition(asset.verified(data))
        }
        let bytes = Data("abc".utf8)
        let test = TinyASRPack.Asset(name: "test", bytes: 3, sha256: "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        precondition(test.verified(bytes) && !test.verified(Data("abd".utf8)))
        do {
            _ = try TinyASRPack.Asset.inflateModel(Data(repeating: 255, count: 24))
            fatalError("Invalid gzip accepted")
        } catch TinyASRError.integrity {}
        let cancelled = Task {
            while !Task.isCancelled { await Task.yield() }
            return try await en.model.load(in: empty)
        }
        cancelled.cancel()
        do {
            _ = try await cancelled.value
            fatalError("Cancelled model load succeeded")
        } catch is CancellationError {}
        precondition(!FileManager.default.fileExists(atPath: empty.path))

        var transcript = TinyASRTranscript()
        func consume(_ json: String) throws -> TinyASRTranscript.Update? {
            try transcript.consume(Data(json.utf8))
        }
        let first = try consume(#"[{"type":"partial","open":[],"tail":[{"text":"Take"},{"text":"too"}]}]"#)
        precondition(first?.text == "Take too")
        let revised = try consume(#"[{"type":"partial","open":[{"text":"Take"}],"tail":[{"text":"two"}]}]"#)
        precondition(revised?.text == "Take two")
        let final = try consume(#"[{"type":"commit","words":[{"text":"Take"},{"text":"two"}]},{"type":"eou"}]"#)
        precondition(final == nil)
        let next = try consume(#"[{"type":"partial","tail":[{"text":"words"},{"text":"!","join":true}]}]"#)
        precondition(next?.text == "Take two words!")
        let repeats = Array(repeating: #"{"text":"go"}"#, count: 100).joined(separator: ",")
        let end = try consume(#"[{"type":"commit","words":[\#(repeats)]}]"#)
        precondition(end?.resetAfter == true)
        let reset = try consume(#"[{"type":"partial","tail":[{"text":"again"}]}]"#)
        precondition(reset?.text == "again")
        let script = ["[camera", "cue]", "This", "is", "Orbit."]
        let matcher = VoiceScriptMatcher(words: script)
        precondition(matcher.upcomingWords(in: script) == ["This", "is", "Orbit."])
        print("TinyASR ABI, language selection, integrity, cancellation, script context and transcript checks passed")

        if CommandLine.arguments.count > 2 {
            for path in CommandLine.arguments.dropFirst(2) {
                try await stream(pack: en, script: CommandLine.arguments[1], url: URL(filePath: path))
            }
        }
    }

    @MainActor static func stream(pack: TinyASRPack, script: String, url: URL) async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        precondition(file.length > 0)
        let words = script.split(separator: " ").map(String.init)
        var matcher = VoiceScriptMatcher(words: words, english: true)
        let context = matcher.upcomingWords(in: words)
        let decoder = try await TinyASRDecoder.open(pack: pack, vocabulary: context, directory: directory)
        precondition(pack.downloadSize(in: directory) == 0)
        precondition(!FileManager.default.fileExists(atPath: directory.path))
        var updates = [String]()
        var advances = 0
        let input = TinyASRInput(decoder: decoder) { result in
            switch result {
            case .success(let update):
                let before = matcher.nextWord
                updates.append(update.text)
                matcher.consume(update.text)
                precondition(matcher.nextWord >= before)
                if matcher.nextWord > before { advances += 1 }
            case .failure(let error):
                fatalError(error.localizedDescription)
            }
        }
        defer { input.stop() }
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
        // Reuse the same storage on every callback, as a microphone tap may do.
        func silence(_ seconds: Double) async throws {
            buffer.frameLength = buffer.frameCapacity
            for channel in 0..<Int(format.channelCount) {
                buffer.floatChannelData![channel].update(repeating: 0, count: Int(buffer.frameLength))
            }
            for _ in 0..<Int(seconds * format.sampleRate / Double(buffer.frameLength)) {
                input.append(buffer)
                try await Task.sleep(for: .milliseconds(10))
            }
        }
        try await silence(0.6)
        precondition(matcher.nextWord == 0)
        input.updateContext(context)
        while file.framePosition < file.length {
            try file.read(into: buffer, frameCount: buffer.frameCapacity)
            input.append(buffer)
            try await Task.sleep(for: .milliseconds(10))
        }
        precondition(advances >= 4, "Follow Voice must advance repeatedly while audio is still arriving")
        try await silence(2)
        try await Task.sleep(for: .milliseconds(200))
        print(url.lastPathComponent, format.sampleRate, "Hz,", format.channelCount, "channels,", updates.count,
              "updates,", advances, "cue changes, reached word", matcher.nextWord, "of", words.count, updates.last ?? "")
        precondition(updates.count >= 2 && matcher.nextWord == words.count)
    }
}
