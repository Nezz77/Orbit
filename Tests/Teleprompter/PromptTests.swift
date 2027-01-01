import AppKit
import AVFoundation
@testable import Orbit

@MainActor
private final class TestSpeech: PromptSpeechInput {
    var words: ((String) -> Void)?
    var denied = false
    var listening = false
    var engine: PromptSpeechEngine?
    var locale: Locale?
    var context = [String]()

    func start(
        tracksWords: Bool, engine: PromptSpeechEngine, locale: Locale, vocabulary: [String],
        downloadProgress: @escaping @MainActor (Int) -> Void,
        receiveLevel: @escaping (Double) -> Void,
        receiveWords: @escaping (String) -> Void,
        recognitionReset: @escaping () -> Void,
        failed: @escaping (Error) -> Void
    ) async throws {
        if denied { throw PromptError.microphonePermission }
        self.engine = engine
        self.locale = locale
        context = vocabulary
        listening = true
        words = tracksWords ? receiveWords : nil
    }

    func updateContext(_ words: [String]) {
        context = words
    }

    func stop() {
        listening = false
        words = nil
    }
}

@main struct PromptTests {
    static func checkGeometry() {
        let screen = CGRect(x: -1512, y: 100, width: 1512, height: 982)
        let visible = screen.insetBy(dx: 0, dy: 38)
        let size = CGSize(width: 620, height: 256)
        let camera = NotchGeometry(displayFrame: screen, safeTop: 32, leftAreaWidth: 650, rightAreaWidth: 670)
        let frame = camera.promptFrame(size: size, visibleFrame: visible)
        precondition(frame.midX == screen.minX + 746 && frame.maxY == screen.maxY)
        precondition(camera.surfaceFrame(expanded: false).midX == frame.midX)
        precondition(camera.promptFrame(size: size, visibleFrame: screen) == frame)
        let flat = NotchGeometry(displayFrame: screen, safeTop: 0, leftAreaWidth: nil, rightAreaWidth: nil)
        let fallback = flat.promptFrame(size: size, visibleFrame: visible)
        precondition(fallback.midX == screen.midX && fallback.maxY == screen.maxY)
        print("Cutout, hidden menu bar, offset display and fallback checks passed")
    }

    @MainActor static func main() async throws {
        var transcript = AppleSpeechTranscript()
        let first = CMTimeRange(start: .zero, duration: CMTime(value: 1, timescale: 1))
        let second = CMTimeRange(start: first.end, duration: first.duration)
        precondition(transcript.update(range: first, text: "The 1", final: false).text == "The 1")
        precondition(transcript.update(range: first, text: "The first", final: false).text == "The first")
        precondition(transcript.update(range: second, text: "light", final: false).text == "The first light")
        let earlier = transcript.update(range: first, text: "The first", final: true)
        precondition(!earlier.reset && earlier.text == "The first light")
        let last = transcript.update(range: second, text: "light.", final: true)
        precondition(last.reset && last.text == "The first light.")
        precondition(transcript.update(range: second, text: "New sentence", final: false).text == "New sentence")
        print("Apple Speech partial revisions and sentence boundary checks passed")
        checkGeometry()
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let suite = UUID().uuidString
        let folder = URL.temporaryDirectory.appending(path: suite)
        let defaults = UserDefaults(suiteName: suite)!
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: folder)
            defaults.removePersistentDomain(forName: suite)
        }
        let script = "The first light reaches the mountain. Below the ridge, a river winds through the valley. "
        try String(repeating: script, count: 20).write(to: folder.appending(path: "Draft.txt"), atomically: true, encoding: .utf8)
        let input = TestSpeech()
        let model = PrompterModel(defaults: defaults, storage: folder, speech: input)
        precondition(model.speechEngine == .apple)
        precondition(model.autoScrollEnabled)
        model.placement = .notch
        model.setFollowVoice(true)
        precondition(model.followsVoice && !model.autoScrollEnabled)
        model.setFollowVoice(false)
        precondition(!PrompterModel(defaults: defaults, storage: folder).autoScrollEnabled)
        model.start()
        try await Task.sleep(for: .milliseconds(400))
        precondition(model.isPresenting && !model.isPreparing && !model.isPlaying && model.currentWord == 0)
        let panel = app.windows.first { $0.title == "Orbit Teleprompter" && $0.isVisible }!
        let screen = NSScreen.orbitNotchedScreen ?? NSScreen.main!
        let geometry = NotchGeometry(screen: screen)
        print("Camera inset", screen.safeAreaInsets.top, "screen", screen.frame, "overlay", panel.frame)
        func checkFrame() {
            let size = CGSize(width: model.overlayWidth, height: model.overlayHeight)
            let expected = geometry.promptFrame(size: size, visibleFrame: screen.visibleFrame)
            precondition(abs(panel.frame.maxY - expected.maxY) < 1 && abs(panel.frame.midX - expected.midX) < 1)
            precondition(panel.frame.size == expected.size)
            precondition(panel.frame.maxY == screen.frame.maxY && panel.level > .mainMenu)
        }
        checkFrame()
        let originalLines = model.lines
        let originalWords = model.script.split(whereSeparator: \.isWhitespace).map(String.init)
        precondition(model.fontSize == 30 && originalLines.flatMap(\.words) == originalWords)
        model.seek(to: 97)
        model.fontSize = PrompterModel.fontSizeRange.lowerBound
        try await Task.sleep(for: .milliseconds(250))
        let compactLines = model.lines
        precondition(compactLines.count < originalLines.count)
        precondition(compactLines.first!.words.count > originalLines.first!.words.count)
        precondition(compactLines.flatMap(\.words) == originalWords && model.currentWord == 97)
        precondition(PrompterModel(defaults: defaults, storage: folder).fontSize == 12)
        model.overlayWidth = 480
        model.overlayHeight = 200
        try await Task.sleep(for: .milliseconds(250))
        checkFrame()
        precondition(model.lines.count > compactLines.count && model.currentWord == 97)
        model.fontSize = PrompterModel.fontSizeRange.upperBound
        try await Task.sleep(for: .milliseconds(250))
        precondition(model.lines.count > originalLines.count)
        precondition(model.currentWord == 97 && model.totalWords == originalWords.count)
        for line in model.lines {
            precondition(line.words.elementsEqual(originalWords[line.id..<line.end]))
        }
        print("Font size, window width, saved preferences and word index checks passed")
        model.fontSize = 30
        model.stop()
        precondition(!panel.isVisible && !model.isPresenting)

        model.wordsPerMinute = 360
        model.start()
        try await Task.sleep(for: .milliseconds(250))
        model.seek(to: 16)
        try await Task.sleep(for: .milliseconds(600))
        print("Manual seek", model.currentWord)
        precondition(model.currentWord == 16 && !model.isPlaying)
        func scrollArea(_ view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView { return scroll }
            for child in view.subviews {
                if let scroll = scrollArea(child) { return scroll }
            }
            return nil
        }
        let secondPanel = app.windows.first { $0.title == "Orbit Teleprompter" && $0.isVisible }!
        if secondPanel.occlusionState.contains(.visible) {
            let scroll = scrollArea(secondPanel.contentView!)!
            let start = scroll.contentView.bounds.origin.y
            // Deliver the wheel to this view only. A locked display suppresses input.
            let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -240, wheel2: 0, wheel3: 0)!
            scroll.scrollWheel(with: NSEvent(cgEvent: wheel)!)
            try await Task.sleep(for: .milliseconds(600))
            print("Scrolled from", start, "to", scroll.contentView.bounds.origin.y, "word", model.currentWord)
            precondition(model.currentWord > 16)
        } else {
            print("SKIP wheel input because the panel is not visible")
        }
        let resumeWord = model.currentWord
        model.setAutoScroll(true)
        try await Task.sleep(for: .milliseconds(650))
        precondition(model.currentWord > resumeWord && model.isPlaying)
        model.setAutoScroll(false)
        let frozen = model.currentWord
        try await Task.sleep(for: .milliseconds(600))
        precondition(model.currentWord == frozen && !model.isPlaying)
        model.togglePlaying()
        precondition(model.isPlaying && model.autoScrollEnabled)
        model.togglePlaying()
        precondition(!model.isPlaying && model.autoScrollEnabled)
        model.stop()
        print("Manual mode, resize, seek, resume and pause checks passed")

        model.setFollowVoice(true)
        precondition(PrompterModel(defaults: defaults, storage: folder).followsVoice)
        model.start()
        try await Task.sleep(for: .milliseconds(300))
        precondition(model.followsVoice && !model.autoScrollEnabled && model.isPlaying && input.listening)
        precondition(input.engine == .apple)
        input.words?("The FIRST light")
        precondition(model.currentWord == 3 && model.voiceStatus == .following)
        let lineCount = model.lines.count
        model.fontSize = 16
        try await Task.sleep(for: .milliseconds(250))
        precondition(model.lines.count < lineCount && model.currentWord == 3)
        precondition(model.isPlaying && input.listening)
        input.words?("The first light reaches the mountain")
        precondition(model.currentWord == 6)
        input.words?("The first light reaches the mountain")
        input.words?("The first light reaches the mountain nonsense")
        try await Task.sleep(for: .milliseconds(600))
        precondition(model.currentWord == 6)
        input.words?("The first light reaches the mountain nonsense below the ridge")
        precondition(model.currentWord == 9)
        input.words?("The first light reaches the mountain nonsense below the ridge nothing relevant was said today")
        precondition(model.voiceStatus == .lost && model.currentWord == 9)
        model.seek(to: 0)
        precondition(model.voiceStatus == .listening)
        input.words?("The first light reaches the mountain nonsense below the ridge nothing relevant was said today the first")
        precondition(model.currentWord == 2 && model.voiceStatus == .following)
        model.seek(to: 9)
        model.togglePlaying()
        precondition(!input.listening && !model.isPlaying && model.followsVoice)
        model.togglePlaying()
        try await Task.sleep(for: .milliseconds(150))
        input.words?("a river")
        precondition(model.currentWord == 11)
        model.setAutoScroll(true)
        precondition(!model.followsVoice && !input.listening && model.isPlaying)
        try await Task.sleep(for: .milliseconds(500))
        precondition(model.currentWord > 11)
        model.setFollowVoice(true)
        try await Task.sleep(for: .milliseconds(150))
        let reading = model.currentWord
        model.setFollowVoice(false)
        try await Task.sleep(for: .milliseconds(300))
        precondition(model.mode == .manual && !input.listening && model.currentWord == reading)
        model.setFollowVoice(true)
        model.setAutoScroll(true)
        try await Task.sleep(for: .milliseconds(150))
        precondition(model.autoScrollEnabled && !input.listening && model.isPlaying)
        input.denied = true
        model.setFollowVoice(true)
        try await Task.sleep(for: .milliseconds(150))
        precondition(model.mode == .manual && !input.listening && model.errorMessage != nil && model.isPresenting)
        model.stop()
        print("Voice tracking, silence, mode switching and permission failure checks passed")

        input.denied = false
        model.speechLanguage = "en-GB"
        model.speechEngine = .tinyASR
        model.tinyLanguage = "si-LK"
        let restored = PrompterModel(defaults: defaults, storage: folder)
        precondition(restored.speechEngine == .tinyASR && restored.speechLocale.language.languageCode?.identifier == "si")
        restored.speechEngine = .apple
        precondition(restored.speechLocale.identifier == "en-GB")
        model.tinyLanguage = "en-US"
        model.setFollowVoice(true)
        model.start()
        try await Task.sleep(for: .milliseconds(250))
        precondition(input.engine == .tinyASR && input.locale?.identifier == "en-US")
        precondition(input.context == Array(originalWords.prefix(160)))
        input.words?("The first light")
        precondition(model.currentWord == 3)
        model.seek(to: 91)
        precondition(input.context == Array(originalWords.dropFirst(91).prefix(160)))
        model.seek(to: 0)
        precondition(input.context.first == "The")
        model.togglePlaying()
        model.speechEngine = .apple
        model.togglePlaying()
        try await Task.sleep(for: .milliseconds(150))
        precondition(input.engine == .apple && input.locale?.identifier == "en-GB")
        model.stop()
        print("TinyASR preferences, nearby script context and Apple Speech switching passed")
    }
}
