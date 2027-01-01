import SwiftUI
import UniformTypeIdentifiers

struct PromptFontSizeControl: View {
    let model: PrompterModel

    var body: some View {
        HStack(spacing: 0) {
            sizeButton(increase: false)
            ViewThatFits(in: .horizontal) {
                Text("\(Int(model.fontSize)) pt").fixedSize()
                Text("\(Int(model.fontSize))").fixedSize()
            }
            .font(.system(size: 11, weight: .medium))
            .monospacedDigit()
            .accessibilityLabel("Script font size, \(Int(model.fontSize)) points")
            sizeButton(increase: true)
        }
        .padding(.horizontal, 3)
        .glassEffect(.regular, in: .capsule)
    }

    private func sizeButton(increase: Bool) -> some View {
        let range = PrompterModel.fontSizeRange
        let title = increase ? "Increase script font size" : "Decrease script font size"
        return Button {
            let next = model.fontSize + (increase ? 1 : -1)
            model.fontSize = min(range.upperBound, max(range.lowerBound, next))
        } label: {
            Image(systemName: increase ? "textformat.size.larger" : "textformat.size.smaller")
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 25, height: 25)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .disabled(increase ? model.fontSize >= range.upperBound : model.fontSize <= range.lowerBound)
        .accessibilityLabel(title)
        .help(title)
    }
}

struct PromptAutoScrollSwitch: View {
    let model: PrompterModel

    var body: some View {
        Toggle("Auto-scroll", isOn: Binding(
            get: { model.autoScrollEnabled },
            set: { model.setAutoScroll($0) }
        ))
        .toggleStyle(OrbitSwitch())
        .fixedSize()
        .help("Turn off to scroll by hand. Turn on to resume from the current line.")
    }
}

struct PromptVoiceButton: View {
    let model: PrompterModel

    var body: some View {
        Toggle(isOn: Binding(get: { model.followsVoice }, set: model.setFollowVoice)) {
            Label("Follow Voice", systemImage: model.followsVoice ? "waveform" : "mic")
                .font(.system(size: 12, weight: .semibold))
                .fixedSize()
        }
        .toggleStyle(.button)
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .tint(model.followsVoice ? Color.orbitMint : nil)
        .accessibilityValue(model.followsVoice ? "On" : "Off")
        .help("Match the script to your spoken words. Turn off to read manually.")
    }
}

struct PlaybackSettings: View {
    @Environment(\.workspaceSize) private var size
    @Bindable var prompter: PrompterModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Namespace private var modeIndicator
    private let columnSpacing: CGFloat = 44
    private var stacked: Bool { size.width < 740 }

    private static let languages: [(id: String, name: String)] = [
        ("automatic", "System language"), ("en-US", "English (US)"), ("en-GB", "English (UK)"),
        ("fr-FR", "French"), ("de-DE", "German"), ("ja-JP", "Japanese"), ("es-ES", "Spanish")
    ]
    private static let tinyLanguages: [(id: String, name: String)] = languages + [
        ("hi-IN", "Hindi"), ("it-IT", "Italian"), ("pt-PT", "Portuguese"),
        ("si-LK", "Sinhala"), ("ta-LK", "Tamil")
    ]

    var body: some View {
        OrbitCard {
            VStack(alignment: .leading, spacing: 14) {
                header
                VStack(alignment: .leading, spacing: 8) {
                    if prompter.autoScrollEnabled { timing }
                    speechSettings
                }
                Divider()
                OrbitStack(below: 740, spacing: columnSpacing, rowSpacing: 14, alignment: .top) {
                    textSettings
                    if stacked { Divider() }
                    overlaySettings
                }
                .overlay { if !stacked { HStack { Divider() } } }
            }
        }
    }

    private var header: some View {
        OrbitStack(below: 740, rowSpacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                OrbitSectionTitle(title: "Playback")
                if prompter.followsVoice && prompter.isPlaying {
                    let lost = prompter.voiceStatus == .lost
                    Label(lost ? "Click the line you’re reading to get back on track." : prompter.voiceStatus.rawValue,
                          systemImage: lost ? "hand.tap" : "waveform")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(lost ? Color.orbitAmber : .orbitMint)
                } else {
                    Text(prompter.mode.detail)
                        .font(.callout)
                        .foregroundStyle(.primary.opacity(0.75))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 2) {
                modeButton("Manual", icon: "hand.draw", selected: prompter.mode == .manual) {
                    prompter.selectMode(.manual)
                }
                modeButton("Auto-scroll", icon: "arrow.down.to.line", selected: prompter.autoScrollEnabled) {
                    prompter.setAutoScroll(true)
                }
                modeButton("Follow Voice", icon: "waveform", selected: prompter.followsVoice) {
                    prompter.setFollowVoice(true)
                }
            }
            .fixedSize()
            .padding(3)
            .glassEffect(.regular, in: .capsule)
            .animation(reduceMotion ? nil : .smooth(duration: 0.26), value: prompter.mode)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Playback mode")
        }
    }

    private func modeButton(_ title: String, icon: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(selected ? (scheme == .dark ? Color.ink : .white) : .primary)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background {
                    if selected {
                        Capsule()
                            .fill(prompter.followsVoice ? Color.orbitMint : .orbitAccent)
                            .matchedGeometryEffect(id: "mode", in: modeIndicator)
                    }
                }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var timing: some View {
        OrbitStack(below: 850, spacing: columnSpacing, rowSpacing: 8) {
            row("Pace") {
                OrbitPicker("Pace", selection: Binding(get: { prompter.mode }, set: prompter.selectMode),
                            options: [.classic, .voiceActivated], showsLabel: false, name: \.title)
            }
            slider("Speed", value: $prompter.wordsPerMinute, range: 40...360, step: 5,
                   display: "\(Int(prompter.wordsPerMinute)) wpm")
        }
    }

    @ViewBuilder private var speechSettings: some View {
        let tiny = prompter.speechEngine == .tinyASR
        let languages = tiny ? Self.tinyLanguages : Self.languages
        OrbitStack(below: 850, spacing: columnSpacing, rowSpacing: 8) {
            row("Speech engine") {
                Picker("Speech engine", selection: $prompter.speechEngine) {
                    ForEach(PromptSpeechEngine.allCases, id: \.self) { engine in
                        Text(engine.rawValue).tag(engine)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 268, alignment: .trailing)
            }
            row("Speech language") {
                OrbitPicker("Speech language", selection: tiny ? $prompter.tinyLanguage : $prompter.speechLanguage,
                            options: languages.map(\.id), showsLabel: false) { id in
                    languages.first { $0.id == id }?.name ?? id
                }
            }
        }
        .disabled(prompter.followsVoice && (prompter.isPlaying || prompter.isPreparing))
        if prompter.followsVoice && prompter.isPlaying {
            Text("Pause to change the speech engine or language.")
                .font(.callout)
                .foregroundStyle(.primary.opacity(0.75))
        } else if tiny, !prompter.isPreparing {
            if let pack = TinyASRPack(locale: prompter.speechLocale) {
                let size = pack.downloadSize()
                let amount = ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
                Label {
                    Text(size == 0 ? (pack.model.isBundled ? "Built into Orbit. Ready offline." : "Ready offline. Speech stays on this Mac.") :
                            "First use downloads \(amount). Speech stays on this Mac.")
                        .foregroundStyle(.primary.opacity(0.75))
                } icon: {
                    Image(systemName: size == 0 ? "checkmark.circle.fill" : "arrow.down.circle")
                        .foregroundStyle(size == 0 ? Color.orbitMint : .orbitAccent)
                }
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                Label("Choose a language supported by TinyASR.", systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(Color.orbitAmber)
            }
        }
    }

    private var textSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            section("Text & cues", icon: "textformat")
            choice("Font", selection: $prompter.fontFamily)
            HStack(spacing: 10) {
                Text("Font size").accessibilityHidden(true)
                Slider(value: $prompter.fontSize, in: PrompterModel.fontSizeRange, step: 1)
                    .accessibilityLabel("Script font size")
                    .accessibilityValue("\(Int(prompter.fontSize)) points")
                PromptFontSizeControl(model: prompter).fixedSize()
            }
            .frame(minHeight: 28)
            row("Alignment") {
                Picker("Alignment", selection: $prompter.textAlignment) {
                    Label("Leading", systemImage: "text.alignleft").tag(PromptAlignment.leading)
                    Label("Center", systemImage: "text.aligncenter").tag(PromptAlignment.center)
                    Label("Trailing", systemImage: "text.alignright").tag(PromptAlignment.trailing)
                }
                .labelsHidden()
                .labelStyle(.iconOnly)
                .pickerStyle(.segmented)
                .controlSize(.large)
                .fixedSize()
            }
            choice("Reading position", selection: $prompter.readingPosition)
            row("Highlight") { highlights }
            choice("Unread brightness", selection: $prompter.cueBrightness)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var highlights: some View {
        HStack(spacing: 2) {
            ForEach(PromptFontColor.allCases) { color in
                let selected = color == prompter.fontColor
                Button { prompter.fontColor = color } label: {
                    Circle()
                        .fill(color.highlightColor)
                        .frame(width: 19, height: 19)
                        .overlay {
                            if selected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.black)
                            }
                        }
                        .frame(width: 26, height: 26)
                        .overlay { if selected { Circle().strokeBorder(.primary, lineWidth: 1.5) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(color.rawValue) highlight")
                .accessibilityAddTraits(selected ? .isSelected : [])
                .help(color.rawValue)
            }
        }
    }

    private var overlaySettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            section("Overlay", icon: "macwindow")
            choice("Placement", selection: $prompter.placement)
                .disabled(prompter.isPresenting || prompter.isPreparing)
            if prompter.placement != .fullscreen {
                slider("Width", value: $prompter.overlayWidth, range: prompter.widthRange,
                       step: prompter.placement == .floating ? nil : 20,
                       display: "\(Int(prompter.overlayWidth)) pt")
                slider("Height", value: $prompter.overlayHeight, range: prompter.heightRange,
                       step: prompter.placement == .floating ? nil : 16,
                       display: "\(Int(prompter.overlayHeight)) pt")
            }
            slider("Opacity", value: $prompter.overlayOpacity, range: 0.45...1, step: 0.05,
                   display: "\(Int((prompter.overlayOpacity * 100).rounded()))%")
            Toggle(isOn: $prompter.mirrored) {
                Text("Mirror script").frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(OrbitSwitch())
            .frame(minHeight: 28)
            choice("Mirror axis", selection: $prompter.mirrorAxis)
                .disabled(!prompter.mirrored)
                .opacity(prompter.mirrored ? 1 : 0.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func section(_ title: String, icon: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon).foregroundStyle(Color.orbitAccent).accessibilityHidden(true)
            Text(title)
        }
        .font(.headline)
        .accessibilityAddTraits(.isHeader)
        .padding(.bottom, 3)
    }

    private func row(_ title: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .fixedSize()
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
            control()
        }
        .frame(maxWidth: .infinity, minHeight: 28)
    }

    private func choice<Value>(_ title: String, selection: Binding<Value>) -> some View
    where Value: Hashable & CaseIterable & RawRepresentable, Value.RawValue == String {
        row(title) {
            OrbitPicker(title, selection: selection, showsLabel: false)
        }
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>,
                        step: Double?, display: String) -> some View {
        HStack(spacing: 10) {
            Text(title).frame(width: 60, alignment: .leading).accessibilityHidden(true)
            Group {
                if let step {
                    Slider(value: value, in: range, step: step)
                } else {
                    Slider(value: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0.rounded() }), in: range)
                }
            }
            .accessibilityLabel(title)
            .accessibilityValue(display)
            Text(display)
                .monospacedDigit()
                .frame(width: 64, alignment: .trailing)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, minHeight: 28)
    }
}

struct PrompterView: View {
    @Environment(\.workspaceSize) private var size
    @Bindable var prompter: PrompterModel
    @State private var importing = false
    private var sideBySide: Bool { size.width >= 1380 }

    var body: some View {
        WorkspaceScroll {
            WorkspaceHeader(title: "Teleprompter", subtitle: "Write a script and read it from a window near your camera.") {
                if prompter.isPresenting || prompter.isPreparing {
                    Button("Stop", systemImage: "stop.fill") { prompter.stop() }
                        .buttonStyle(.glass)
                        .controlSize(.large)
                    if prompter.isPresenting && !prompter.isPreparing {
                        Button(prompter.isPlaying ? "Pause" : prompter.mode == .manual ? "Start auto-scroll" : "Resume",
                               systemImage: prompter.isPlaying ? "pause.fill" : "play.fill") {
                            prompter.togglePlaying()
                        }
                        .buttonStyle(.glassProminent)
                        .controlSize(.large)
                    }
                } else {
                    Button("Start", systemImage: "play.fill") { prompter.start() }
                        .buttonStyle(.glassProminent)
                        .controlSize(.large)
                        .disabled(prompter.wordCount == 0)
                        .keyboardShortcut(.return, modifiers: .command)
                }
            }

            if let error = prompter.errorMessage {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .foregroundStyle(Color.orbitAmber)
                    .accessibilityAddTraits(.updatesFrequently)
            }
            if prompter.isPreparing {
                ProgressView(prompter.preparationText)
                    .controlSize(.small)
            }

            OrbitStack(below: 1380, spacing: 20, rowSpacing: 18, alignment: .top) {
                OrbitCard {
                    VStack(alignment: .leading, spacing: 11) {
                        HStack {
                            OrbitSectionTitle(title: "Script")
                            Spacer()
                            Text(prompter.wordCount.formatted() + (prompter.wordCount == 1 ? " word" : " words"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            Button("Import Text…", systemImage: "doc.badge.plus") { importing = true }
                                .buttonStyle(.glass)
                                .disabled(prompter.isPresenting || prompter.isPreparing)
                        }

                        ZStack(alignment: .topLeading) {
                            TextEditor(text: $prompter.script)
                                .font(.system(size: 16))
                                .lineSpacing(5)
                                .scrollContentBackground(.hidden)
                                .padding(9)
                                .frame(minHeight: sideBySide ? max(380, size.height - 310) : max(150, size.height * 0.28))
                                .disabled(prompter.isPresenting || prompter.isPreparing)
                                .accessibilityLabel("Teleprompter script")
                            if prompter.script.isEmpty {
                                Text("Type or paste your script here…")
                                    .font(.system(size: 16))
                                    .foregroundStyle(.tertiary)
                                    .padding(.leading, 14)
                                    .padding(.top, 12)
                                    .allowsHitTesting(false)
                                    .accessibilityHidden(true)
                            }
                        }
                        .background(.background.opacity(0.68), in: RoundedRectangle(cornerRadius: 13))
                        .overlay {
                            RoundedRectangle(cornerRadius: 13)
                                .strokeBorder(.primary.opacity(0.09))
                                .allowsHitTesting(false)
                        }

                        if prompter.isPresenting {
                            ProgressView(value: prompter.progress)
                                .accessibilityLabel("Script progress")
                        }
                    }
                }
                .frame(width: sideBySide ? size.width * 0.37 : nil)

                PlaybackSettings(prompter: prompter)
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                let didAccess = url.startAccessingSecurityScopedResource()
                defer { if didAccess { url.stopAccessingSecurityScopedResource() } }
                prompter.importScript(from: url)
            case .failure(let error):
                prompter.errorMessage = error.localizedDescription
            }
        }
    }
}
