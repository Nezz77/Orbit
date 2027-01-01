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

struct PrompterView: View {
    @Bindable var prompter: PrompterModel
    @State private var importing = false

    private static let languages: [(id: String, name: String)] = [
        ("automatic", "System language"), ("en-US", "English (US)"), ("en-GB", "English (UK)"),
        ("fr-FR", "French"), ("de-DE", "German"), ("ja-JP", "Japanese"), ("es-ES", "Spanish")
    ]
    private static let tinyLanguages: [(id: String, name: String)] = languages + [
        ("hi-IN", "Hindi"), ("it-IT", "Italian"), ("pt-PT", "Portuguese"),
        ("si-LK", "Sinhala"), ("ta-LK", "Tamil")
    ]

    @ViewBuilder private var speechSettings: some View {
        let tiny = prompter.speechEngine == .tinyASR
        let languages = tiny ? Self.tinyLanguages : Self.languages
        Group {
            OrbitPicker("Speech engine", selection: $prompter.speechEngine)
            OrbitPicker("Speech language", selection: tiny ? $prompter.tinyLanguage : $prompter.speechLanguage,
                        options: languages.map(\.id)) { id in
                languages.first { $0.id == id }?.name ?? id
            }
        }
        .disabled(prompter.followsVoice && (prompter.isPlaying || prompter.isPreparing))
        if tiny, !prompter.isPlaying, !prompter.isPreparing {
            if let pack = TinyASRPack(locale: prompter.speechLocale) {
                let size = pack.downloadSize()
                let amount = ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
                Label(size == 0 ? "Ready offline. Speech stays on this Mac." :
                        "First use downloads \(amount). Speech stays on this Mac.",
                      systemImage: size == 0 ? "checkmark.circle" : "arrow.down.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Label("Choose a language supported by TinyASR.", systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(Color.orbitAmber)
            }
        }
    }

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
                            .frame(minHeight: 210)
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

            OrbitCard {
                VStack(alignment: .leading, spacing: 15) {
                    HStack {
                        OrbitSectionTitle(title: "Playback")
                        Spacer()
                        PromptVoiceButton(model: prompter)
                        PromptAutoScrollSwitch(model: prompter)
                    }
                    HStack(alignment: .top, spacing: 22) {
                        VStack(alignment: .leading, spacing: 12) {
                            if prompter.autoScrollEnabled {
                                OrbitPicker("Pace", selection: Binding(get: { prompter.mode }, set: prompter.selectMode),
                                            options: [.classic, .voiceActivated], name: \.title)
                            }
                            OrbitPicker("Placement", selection: $prompter.placement)
                                .disabled(prompter.isPresenting || prompter.isPreparing)
                            if !prompter.autoScrollEnabled {
                                speechSettings
                            }
                            if prompter.followsVoice && prompter.isPlaying {
                                Label(prompter.voiceStatus == .lost ? "Click the line you’re reading to get back on track." : prompter.voiceStatus.rawValue,
                                      systemImage: prompter.voiceStatus == .lost ? "hand.tap" : "waveform")
                                    .font(.callout.weight(.medium))
                                    .foregroundStyle(prompter.voiceStatus == .lost ? Color.orbitAmber : .orbitMint)
                            }
                            Text(prompter.mode.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        VStack(alignment: .leading, spacing: 11) {
                            if prompter.autoScrollEnabled {
                                Slider(value: $prompter.wordsPerMinute, in: 40...360, step: 5) {
                                    Text("\(Int(prompter.wordsPerMinute)) wpm")
                                        .monospacedDigit()
                                        .frame(width: 58, alignment: .leading)
                                }
                                .accessibilityLabel("Words per minute")
                            }
                            HStack(spacing: 10) {
                                Text("Font size")
                                Slider(value: $prompter.fontSize, in: PrompterModel.fontSizeRange, step: 1)
                                    .accessibilityLabel("Script font size")
                                    .accessibilityValue("\(Int(prompter.fontSize)) points")
                                PromptFontSizeControl(model: prompter)
                                    .fixedSize()
                            }
                            OrbitPicker("Font", selection: $prompter.fontFamily)
                            OrbitPicker("Highlight", selection: $prompter.fontColor)
                            OrbitPicker("Alignment", selection: $prompter.textAlignment)
                            Slider(value: $prompter.overlayOpacity, in: 0.45...1.0, step: 0.05) {
                                Text("Opacity \(Int((prompter.overlayOpacity * 100).rounded()))%")
                                    .monospacedDigit()
                                    .frame(width: 96, alignment: .leading)
                            }
                            .accessibilityLabel("Overlay opacity")
                            OrbitPicker("Reading position", selection: $prompter.readingPosition)
                            OrbitPicker("Unread brightness", selection: $prompter.cueBrightness)
                            if prompter.placement != .fullscreen {
                                Slider(value: $prompter.overlayWidth, in: 480...840, step: 20) {
                                    Text("Width \(Int(prompter.overlayWidth)) pt")
                                        .monospacedDigit()
                                        .frame(width: 96, alignment: .leading)
                                }
                                Slider(value: $prompter.overlayHeight, in: 200...500, step: 16) {
                                    Text("Height \(Int(prompter.overlayHeight)) pt")
                                        .monospacedDigit()
                                        .frame(width: 96, alignment: .leading)
                                }
                            }
                            Toggle("Mirror script", isOn: $prompter.mirrored)
                            if prompter.mirrored {
                                OrbitPicker("Mirror axis", selection: $prompter.mirrorAxis)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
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
