import AppKit
import Observation
import SwiftUI

enum PromptMode: String, CaseIterable, Identifiable {
    case manual = "Manual"
    case classic = "Auto-scroll"
    case followSpeech = "Follow Speech"
    case voiceActivated = "Voice Activated"

    var id: Self { self }
    var title: String {
        switch self {
        case .classic: "Fixed Speed"
        case .followSpeech: "Follow Voice"
        default: rawValue
        }
    }

    var detail: String {
        switch self {
        case .manual: "Scroll by hand with your mouse or trackpad."
        case .classic: "Scroll at a steady pace."
        case .followSpeech: "Read at your own pace. Click a line to resume there."
        case .voiceActivated: "Scroll while you speak and pause when you stop."
        }
    }
}

enum PromptPlacement: String, CaseIterable, Identifiable {
    case notch = "Notch"
    case floating = "Floating"
    case fullscreen = "Full Screen"

    var id: Self { self }
}

enum PromptFontFamily: String, CaseIterable, Identifiable {
    case sans = "Sans"
    case serif = "Serif"
    case mono = "Mono"
    case dyslexia = "Dyslexia"

    var id: Self { self }

    var design: Font.Design {
        switch self {
        case .sans: .default
        case .serif: .serif
        case .mono: .monospaced
        case .dyslexia: .rounded
        }
    }
}

enum PromptFontColor: String, CaseIterable, Identifiable {
    case white = "White"
    case yellow = "Yellow"
    case green = "Green"
    case blue = "Blue"
    case pink = "Pink"
    case orange = "Orange"

    var id: Self { self }

    var highlightColor: Color {
        switch self {
        case .white: Color(red: 0.62, green: 0.99, blue: 0.87)
        case .yellow: Color(red: 1.0, green: 0.84, blue: 0.04)
        case .green: Color(red: 0.20, green: 0.84, blue: 0.29)
        case .blue: Color(red: 0.31, green: 0.55, blue: 1.0)
        case .pink: Color(red: 1.0, green: 0.38, blue: 0.57)
        case .orange: Color(red: 1.0, green: 0.62, blue: 0.04)
        }
    }
}

enum PromptAlignment: String, CaseIterable, Identifiable {
    case leading = "Leading"
    case center = "Center"
    case trailing = "Trailing"

    var id: Self { self }

    var textAlignment: TextAlignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }

    var frameAlignment: Alignment {
        switch self {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}

enum PromptMirrorAxis: String, CaseIterable, Identifiable {
    case horizontal = "Horizontal"
    case vertical = "Vertical"
    case both = "Both"

    var id: Self { self }
    var scaleX: CGFloat { (self == .horizontal || self == .both) ? -1 : 1 }
    var scaleY: CGFloat { (self == .vertical || self == .both) ? -1 : 1 }
}

enum PromptReadingPosition: String, CaseIterable, Identifiable {
    case centered = "Centered"
    case nearTop = "Near Top"

    var id: Self { self }
    var anchor: UnitPoint { self == .centered ? .center : .top }
}

enum PromptCueBrightness: String, CaseIterable, Identifiable {
    case dim = "Dim"
    case low = "Low"
    case medium = "Medium"
    case bright = "Bright"

    var id: Self { self }
    var unreadOpacity: Double {
        switch self {
        case .dim: 0.2
        case .low: 0.35
        case .medium: 0.52
        case .bright: 0.8
        }
    }
}

struct PromptLine: Identifiable {
    let id: Int
    let words: [String]
    var end: Int { id + words.count }

    static func wrap(_ words: [String], width: CGFloat, font: NSFont) -> [PromptLine] {
        guard width > 0, !words.isEmpty else { return [] }
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let space = (" " as NSString).size(withAttributes: attributes).width
        var widths: [String: CGFloat] = [:]
        var result: [PromptLine] = []
        var start = 0
        var used: CGFloat = 0
        for (index, word) in words.enumerated() {
            let advance = widths[word] ?? (word as NSString).size(withAttributes: attributes).width
            widths[word] = advance
            // Keep word indices stable for speech and seeking, even for a very long word.
            if index > start && ceil(used + space + advance) > width {
                result.append(PromptLine(id: start, words: Array(words[start..<index])))
                start = index
                used = 0
            }
            used += (index > start ? space : 0) + advance
        }
        result.append(PromptLine(id: start, words: Array(words[start...])))
        return result
    }
}

@MainActor @Observable
final class PrompterModel {
    var script: String {
        didSet {
            guard script != oldValue else { return }
            scheduleDraftSave()
        }
    }

    private(set) var mode: PromptMode
    private var timedMode: PromptMode
    var autoScrollEnabled: Bool { mode == .classic || mode == .voiceActivated }
    var followsVoice: Bool { mode == .followSpeech }
    var placement: PromptPlacement {
        didSet { defaults.set(placement.rawValue, forKey: "prompter.placement") }
    }
    var wordsPerMinute: Double {
        didSet { defaults.set(wordsPerMinute, forKey: "prompter.speed") }
    }
    static let fontSizeRange = 12.0...48.0
    var fontSize: Double {
        didSet { defaults.set(fontSize, forKey: "prompter.fontSize") }
    }
    var mirrored: Bool {
        didSet { defaults.set(mirrored, forKey: "prompter.mirror") }
    }
    var speechLanguage: String {
        didSet { defaults.set(speechLanguage, forKey: "prompter.language") }
    }
    var speechEngine: PromptSpeechEngine {
        didSet { defaults.set(speechEngine.rawValue, forKey: "prompter.speechEngine") }
    }
    var tinyLanguage: String {
        didSet { defaults.set(tinyLanguage, forKey: "prompter.tinyLanguage") }
    }
    var speechLocale: Locale {
        let language = speechEngine == .tinyASR ? tinyLanguage : speechLanguage
        return language == "automatic" ? .current : Locale(identifier: language)
    }
    var preparationText: String {
        if let downloadPercent { return "TinyASR · \(downloadPercent)%" }
        guard followsVoice, speechEngine == .tinyASR, let pack = TinyASRPack(locale: speechLocale) else {
            return "Preparing microphone…"
        }
        return pack.downloadSize() > 0 ? "Downloading TinyASR…" : "Preparing TinyASR…"
    }
    var fontFamily: PromptFontFamily {
        didSet { defaults.set(fontFamily.rawValue, forKey: "prompter.fontFamily") }
    }
    var fontColor: PromptFontColor {
        didSet { defaults.set(fontColor.rawValue, forKey: "prompter.fontColor") }
    }
    var textAlignment: PromptAlignment {
        didSet { defaults.set(textAlignment.rawValue, forKey: "prompter.alignment") }
    }
    var overlayOpacity: Double {
        didSet { defaults.set(overlayOpacity, forKey: "prompter.opacity") }
    }
    var mirrorAxis: PromptMirrorAxis {
        didSet { defaults.set(mirrorAxis.rawValue, forKey: "prompter.mirrorAxis") }
    }
    var readingPosition: PromptReadingPosition {
        didSet { defaults.set(readingPosition.rawValue, forKey: "prompter.readingPosition") }
    }
    var cueBrightness: PromptCueBrightness {
        didSet { defaults.set(cueBrightness.rawValue, forKey: "prompter.cueBrightness") }
    }
    private var notchSize: CGSize
    private var floatingSize: CGSize
    private var overlaySize: CGSize { placement == .floating ? floatingSize : notchSize }

    var overlayWidth: Double {
        get { overlaySize.width }
        set { resizeOverlay(CGSize(width: newValue, height: overlayHeight)) }
    }

    var overlayHeight: Double {
        get { overlaySize.height }
        set { resizeOverlay(CGSize(width: overlayWidth, height: newValue)) }
    }

    var widthRange: ClosedRange<Double> {
        guard placement == .floating else { return 480...840 }
        let available = NSScreen.screens.map { $0.visibleFrame.width - 20 }.max() ?? 840
        return PromptOverlayController.floatingMinimum.width...max(840, available, overlayWidth)
    }

    var heightRange: ClosedRange<Double> {
        guard placement == .floating else { return 200...500 }
        let available = NSScreen.screens.map { $0.visibleFrame.height - 20 }.max() ?? 500
        return PromptOverlayController.floatingMinimum.height...max(500, available, overlayHeight)
    }

    private func resizeOverlay(_ size: CGSize) {
        guard size != overlaySize else { return }
        if placement == .floating {
            saveFloatingSize(size)
        } else {
            notchSize = size
            defaults.set(size.width, forKey: "prompter.overlayWidth")
            defaults.set(size.height, forKey: "prompter.overlayHeight")
        }
        overlay.resize(to: size)
    }

    private func saveFloatingSize(_ size: CGSize) {
        if floatingSize != size { floatingSize = size }
        defaults.set(size.width, forKey: "prompter.floatingWidth")
        defaults.set(size.height, forKey: "prompter.floatingHeight")
    }

    private(set) var isPresenting = false
    private(set) var isPlaying = false
    private(set) var voiceStatus = VoiceStatus.listening
    enum VoiceStatus: String {
        case listening = "Listening"
        case following = "Following"
        case lost = "Pick a line"
    }
    private(set) var isPreparing = false
    private var downloadPercent: Int?
    private(set) var isFinished = false
    private(set) var currentWord = 0
    private(set) var lines: [PromptLine] = []
    private(set) var totalWords = 0
    var errorMessage: String?

    @ObservationIgnored var onPresentationChange: (() -> Void)?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let location: URL
    @ObservationIgnored private let overlay = PromptOverlayController()
    @ObservationIgnored private let speech: any PromptSpeechInput
    @ObservationIgnored private var draftSave: Task<Void, Never>?
    @ObservationIgnored private var setup: Task<Void, Never>?
    @ObservationIgnored private var ticker: Timer?
    @ObservationIgnored private var voice = VoiceActivityDetector()
    @ObservationIgnored private var scriptWords: [String] = []
    @ObservationIgnored private var matcher = VoiceScriptMatcher(words: [])
    @ObservationIgnored private var contextStart = 0
    @ObservationIgnored private var feedbackReset: Task<Void, Never>?
    @ObservationIgnored private var position: Double = 0
    @ObservationIgnored private var lastTick: TimeInterval = 0

    init(defaults: UserDefaults = .standard, storage: URL = OrbitStorage.appSupport,
         speech: (any PromptSpeechInput)? = nil) {
        self.speech = speech ?? PromptSpeech()
        self.defaults = defaults
        location = storage.appending(path: "Draft.txt")
        script = (try? String(contentsOf: storage.appending(path: "Draft.txt"), encoding: .utf8)) ?? ""
        let savedMode = PromptMode(rawValue: defaults.string(forKey: "prompter.mode") ?? "") ?? .classic
        // Earlier builds used one switch for both timed scrolling and speech matching.
        let wasManual = defaults.object(forKey: "prompter.autoScroll") as? Bool == false
        mode = wasManual ? .manual : savedMode
        let savedPace = defaults.string(forKey: "prompter.timedMode") ?? savedMode.rawValue
        timedMode = savedPace == PromptMode.voiceActivated.rawValue ? .voiceActivated : .classic
        placement = PromptPlacement(rawValue: defaults.string(forKey: "prompter.placement") ?? "") ?? .notch
        wordsPerMinute = min(360, max(40, defaults.object(forKey: "prompter.speed") as? Double ?? 135))
        let savedSize = defaults.object(forKey: "prompter.fontSize") as? Double ?? 30
        fontSize = min(Self.fontSizeRange.upperBound, max(Self.fontSizeRange.lowerBound, savedSize))
        mirrored = defaults.bool(forKey: "prompter.mirror")
        speechLanguage = defaults.string(forKey: "prompter.language") ?? "automatic"
        speechEngine = PromptSpeechEngine(rawValue: defaults.string(forKey: "prompter.speechEngine") ?? "") ?? .apple
        tinyLanguage = defaults.string(forKey: "prompter.tinyLanguage") ?? defaults.string(forKey: "prompter.language") ?? "automatic"
        fontFamily = PromptFontFamily(rawValue: defaults.string(forKey: "prompter.fontFamily") ?? "") ?? .sans
        fontColor = PromptFontColor(rawValue: defaults.string(forKey: "prompter.fontColor") ?? "") ?? .white
        textAlignment = PromptAlignment(rawValue: defaults.string(forKey: "prompter.alignment") ?? "") ?? .center
        overlayOpacity = min(1.0, max(0.45, defaults.object(forKey: "prompter.opacity") as? Double ?? 1.0))
        mirrorAxis = PromptMirrorAxis(rawValue: defaults.string(forKey: "prompter.mirrorAxis") ?? "") ?? .horizontal
        readingPosition = PromptReadingPosition(rawValue: defaults.string(forKey: "prompter.readingPosition") ?? "") ?? .centered
        cueBrightness = PromptCueBrightness(rawValue: defaults.string(forKey: "prompter.cueBrightness") ?? "") ?? .medium
        // Migrate the original shared size once. The notch keeps its original keys.
        let original = CGSize(
            width: min(840, max(480, defaults.object(forKey: "prompter.overlayWidth") as? Double ?? 620)),
            height: min(500, max(200, defaults.object(forKey: "prompter.overlayHeight") as? Double ?? 256))
        )
        notchSize = original
        let minimum = PromptOverlayController.floatingMinimum
        floatingSize = CGSize(
            width: max(minimum.width, defaults.object(forKey: "prompter.floatingWidth") as? Double ?? original.width),
            height: max(minimum.height, defaults.object(forKey: "prompter.floatingHeight") as? Double ?? original.height)
        )
        overlay.onFloatingResize = { [weak self] size in self?.saveFloatingSize(size) }
    }

    var wordCount: Int { script.split(whereSeparator: \.isWhitespace).count }
    var progress: Double {
        guard totalWords > 0 else { return 0 }
        return isFinished ? 1 : Double(currentWord) / Double(totalWords)
    }

    func start() {
        guard !isPresenting, !isPreparing else { return }
        scriptWords = script.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !scriptWords.isEmpty else { return }
        overlay.targetScreen = NSApp.keyWindow?.screen ?? NSScreen.main
        totalWords = scriptWords.count
        matcher = VoiceScriptMatcher(words: scriptWords, english: speechLocale.language.languageCode == .english)
        lines = []
        currentWord = 0
        position = 0
        isFinished = false
        errorMessage = nil
        openOverlay()
        if mode != .manual { beginPlayback() }
    }

    func setAutoScroll(_ enabled: Bool) {
        guard enabled != autoScrollEnabled else { return }
        selectMode(enabled ? timedMode : .manual)
    }

    func setFollowVoice(_ enabled: Bool) {
        guard enabled != followsVoice else { return }
        selectMode(enabled ? .followSpeech : .manual)
    }

    func selectMode(_ next: PromptMode) {
        guard next != mode else { return }
        cancelPreparation()
        suspendPlayback()
        errorMessage = nil
        mode = next
        defaults.set(next.rawValue, forKey: "prompter.mode")
        defaults.removeObject(forKey: "prompter.autoScroll")
        if autoScrollEnabled {
            timedMode = next
            defaults.set(next.rawValue, forKey: "prompter.timedMode")
        }
        guard isPresenting, next != .manual else { return }
        if isFinished { seek(to: 0) }
        beginPlayback()
    }

    private func cancelPreparation() {
        setup?.cancel()
        setup = nil
        isPreparing = false
    }

    func stop() {
        cancelPreparation()
        suspendPlayback()
        guard isPresenting else { return }
        isPresenting = false
        overlay.hide()
        onPresentationChange?()
    }

    func togglePlaying() {
        if isPreparing {
            cancelPreparation()
        } else if isPlaying {
            suspendPlayback()
        } else if isPresenting && mode == .manual {
            setAutoScroll(true)
        } else if isPresenting {
            if isFinished { seek(to: 0) }
            beginPlayback()
        }
    }

    func seek(to guess: Int) {
        guard totalWords > 0 else { return }
        let index = min(totalWords - 1, max(0, guess))
        if followsVoice {
            matcher.reset(at: index, newTranscript: false)
            resetFeedback()
        }
        let target = followsVoice && matcher.nextWord < totalWords ? matcher.nextWord : index
        position = Double(target)
        currentWord = target
        refreshSpeechContext()
        isFinished = false
    }

    func importScript(from url: URL) {
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 1_000_000 else { throw PromptError.fileTooLarge }
            var encoding = String.Encoding.utf8
            script = try String(contentsOf: url, usedEncoding: &encoding)
        } catch {
            errorMessage = "Could not import the script. \(error.localizedDescription)"
        }
    }

    func saveDraft() {
        draftSave?.cancel()
        draftSave = nil
        do {
            try OrbitStorage.write(Data(script.utf8), to: location)
        } catch {
            errorMessage = "Could not save the script draft. \(error.localizedDescription)"
        }
    }

    private func scheduleDraftSave() {
        draftSave?.cancel()
        draftSave = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
            self?.saveDraft()
        }
    }

    func reflow(width: CGFloat, font: NSFont) {
        guard isPresenting, width > 0 else { return }
        lines = PromptLine.wrap(scriptWords, width: width, font: font)
    }

    private func refreshSpeechContext() {
        guard isPlaying, followsVoice, speechEngine == .tinyASR,
              currentWord < contextStart || currentWord >= contextStart + 80 else { return }
        contextStart = currentWord
        speech.updateContext(matcher.upcomingWords(in: scriptWords))
    }

    private func beginPlayback() {
        guard mode != .manual, !isPlaying, !isPreparing else { return }
        errorMessage = nil
        if mode == .classic {
            startTicker()
            return
        }

        downloadPercent = nil
        isPreparing = true
        voice.reset()
        if followsVoice {
            let english = speechLocale.language.languageCode == .english
            if matcher.english != english { matcher = VoiceScriptMatcher(words: scriptWords, english: english) }
            matcher.reset(at: currentWord)
            if matcher.nextWord < totalWords {
                currentWord = matcher.nextWord
                position = Double(currentWord)
            }
        }
        setup = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            do {
                contextStart = currentWord
                let tiny = followsVoice && speechEngine == .tinyASR
                try await speech.start(
                    tracksWords: mode == .followSpeech,
                    engine: speechEngine,
                    locale: speechLocale,
                    vocabulary: tiny ? matcher.upcomingWords(in: scriptWords) : matcher.vocabulary,
                    downloadProgress: { [weak self] percent in
                        guard let self, self.isPreparing else { return }
                        self.downloadPercent = percent
                    },
                    receiveLevel: { [weak self] level in
                        self?.voice.process(level: CGFloat(level), at: ProcessInfo.processInfo.systemUptime)
                    },
                    receiveWords: { [weak self] transcript in
                        self?.receive(transcript: transcript)
                    },
                    recognitionReset: { [weak self] in
                        guard let self else { return }
                        self.matcher.reset(at: self.currentWord)
                    },
                    failed: { [weak self] error in
                        self?.selectMode(.manual)
                        self?.errorMessage = error.localizedDescription
                    }
                )
                try Task.checkCancellation()
                setup = nil
                isPreparing = false
                startTicker()
                refreshSpeechContext()
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                selectMode(.manual)
                errorMessage = error.localizedDescription
            }
        }
    }

    private func openOverlay() {
        if !isPresenting {
            isPresenting = true
            if placement == .floating, defaults.object(forKey: "prompter.floatingWidth") == nil {
                saveFloatingSize(floatingSize)
            }
            let view = PromptOverlayView(model: self, notchLayout: overlay.notchLayout)
            overlay.show(placement: placement, size: overlaySize, view: view) { [weak self] in self?.stop() }
            onPresentationChange?()
        }
    }

    private func startTicker() {
        isPlaying = true
        if mode == .followSpeech { return }
        lastTick = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 25.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func suspendPlayback() {
        isPlaying = false
        resetFeedback()
        ticker?.invalidate()
        ticker = nil
        speech.stop()
    }

    private func tick() {
        guard isPlaying, autoScrollEnabled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = min(0.25, now - lastTick)
        lastTick = now
        guard mode != .voiceActivated || voice.isActive(at: now) else { return }
        position += elapsed * wordsPerMinute / 60
        advance(to: Int(position))
    }

    private func resetFeedback() {
        feedbackReset?.cancel()
        feedbackReset = nil
        voiceStatus = .listening
    }

    private func receive(transcript: String) {
        guard isPlaying, followsVoice else { return }
        matcher.consume(transcript)
        let candidate = matcher.nextWord
        if candidate > currentWord {
            position = Double(candidate)
            advance(to: candidate)
            guard isPlaying else { return }
            refreshSpeechContext()
            feedbackReset?.cancel()
            voiceStatus = .following
            feedbackReset = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(1.4)) } catch { return }
                self?.voiceStatus = .listening
            }
        } else if matcher.needsHelp {
            resetFeedback()
            voiceStatus = .lost
        }
    }

    private func advance(to index: Int) {
        guard totalWords > 0 else { return }
        let visible = min(index, totalWords - 1)
        if visible != currentWord { currentWord = visible }
        if index >= totalWords {
            isFinished = true
            suspendPlayback()
        }
    }
}

enum PromptError: LocalizedError {
    case fileTooLarge
    case microphonePermission
    case speechPermission
    case speechUnavailable
    case noAudioInput

    var errorDescription: String? {
        switch self {
        case .fileTooLarge: "Choose a text file smaller than 1 MB."
        case .microphonePermission: "Allow Orbit to use the microphone in System Settings, then try again."
        case .speechPermission: "Allow speech recognition for Orbit in System Settings, then try again."
        case .speechUnavailable: "On-device speech recognition is unavailable for this language. Choose a different language or use Voice Activated."
        case .noAudioInput: "Connect a microphone or choose an input device in Sound settings."
        }
    }
}
