import SwiftUI

struct GesturesView: View {
    @Bindable var controller: GestureController

    var body: some View {
        WorkspaceScroll {
            WorkspaceHeader(
                title: "Trackpad",
                subtitle: controller.modifier == .none
                    ? "Slide one finger along either trackpad edge. No key needed."
                    : "Hold \(controller.modifier.label) and slide one finger along either trackpad edge."
            ) {
                HStack(spacing: 16) {
                    GestureKeyMenu(key: $controller.modifier)
                    Toggle("Edge gestures", isOn: $controller.enabled)
                        .toggleStyle(OrbitSwitch())
                }
            }

            if controller.enabled && !controller.isRunning {
                HStack {
                    Label("Orbit couldn’t connect to a supported trackpad.", systemImage: "exclamationmark.circle")
                        .foregroundStyle(Color.orbitAmber)
                    Button("Try Again") { controller.startTrackpadIfEnabled() }
                        .buttonStyle(.glass)
                }
            }

            if controller.enabled && controller.hasOtherOrbitInstance {
                Label("Multiple copies of Orbit are open. Quit the other copy to avoid handling each gesture twice.",
                      systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(Color.orbitAmber)
            }

            OrbitCard {
                VStack(alignment: .leading, spacing: 15) {
                    HStack {
                        OrbitSectionTitle(title: "Edge controls")
                        Spacer()
                        if controller.enabled && controller.isRunning {
                            Label(controller.activeSlide?.label ?? (controller.hasReceivedTouch ? "Touch detected" : "Waiting for touch"),
                                  systemImage: controller.hasReceivedTouch ? "checkmark.circle.fill" : "hand.point.up.left")
                                .font(.caption)
                                .foregroundStyle(controller.hasReceivedTouch ? Color.orbitMint : .secondary)
                            Button("Reconnect") { controller.startTrackpadIfEnabled() }
                                .buttonStyle(.glass)
                        }
                        Button("Swap Sides", systemImage: "arrow.left.arrow.right") { controller.swapped.toggle() }
                            .buttonStyle(.glass)
                    }
                    TrackpadIllustration(controller: controller)
                    HStack(spacing: 24) {
                        levelControl(controller.left)
                        levelControl(controller.right)
                    }
                }
            }

            OrbitCard {
                VStack(alignment: .leading, spacing: 13) {
                    OrbitSectionTitle(title: "Gesture settings")
                    HStack(spacing: 16) {
                        Label("Hold to activate", systemImage: "keyboard")
                            .font(.system(size: 13, weight: .medium))
                            .fixedSize()
                        Picker("Hold to activate", selection: $controller.modifier) {
                            ForEach(ModifierRequirement.allCases) { option in
                                Text(option.keyTitle).tag(option)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .controlSize(.large)
                        .accessibilityLabel("Hold to activate")
                    }
                    Divider()
                    HStack(alignment: .top, spacing: 25) {
                        VStack(alignment: .leading, spacing: 10) {
                            Slider(value: $controller.edgeWidth, in: 0.10...0.30, step: 0.02) {
                                Text("Edge width \(Int((controller.edgeWidth * 100).rounded()))%")
                                    .monospacedDigit()
                                    .frame(width: 112, alignment: .leading)
                            }
                            Slider(value: $controller.sensitivity, in: 0.5...2.0, step: 0.1) {
                                Text("Sensitivity \(controller.sensitivity.formatted(.number.precision(.fractionLength(1))))×")
                                    .monospacedDigit()
                                    .frame(width: 112, alignment: .leading)
                            }
                            Toggle("Bottom quarter only", isOn: $controller.bottomOnly)
                            Toggle("Flip vertical slide direction", isOn: $controller.flipVerticalEdges)
                            Toggle("Freeze pointer while sliding", isOn: $controller.freezePointer)
                            Toggle("Quarter-step movement", isOn: $controller.precise)
                            Toggle("Fine control with modifiers", isOn: $controller.fineControlWithModifiers)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 10) {
                            Toggle("Haptic feedback", isOn: $controller.haptics)
                            if controller.haptics {
                                Picker("Haptic strength", selection: $controller.hapticStrength) {
                                    ForEach(HapticLevel.allCases) { Text($0.rawValue).tag($0) }
                                }
                            }
                            Toggle("Show Liquid Glass HUD", isOn: $controller.showHUD)
                            Toggle("Double-tap top-right to mute", isOn: $controller.quickMute)
                            Toggle("Bottom edge media controls", isOn: $controller.mediaStrip)
                            if controller.mediaStrip {
                                Toggle("Reverse media strip direction", isOn: $controller.mediaStripReverse)
                                Toggle("Double-tap bottom edge to play/pause", isOn: $controller.tapToPlay)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if controller.mediaStrip && !controller.hasAccessibility {
                        Button("Allow Accessibility for Media Keys…") { controller.requestAccessibility() }
                            .buttonStyle(.glass)
                    }
                }
            }
        }
        .onAppear {
            controller.updatePermissions()
            controller.refreshLevels()
        }
    }

    private func levelControl(_ edge: EdgeAction) -> some View {
        let value = controller.level(for: edge)
        let canAdjust = controller.canAdjust(edge)

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(edge.label, systemImage: edge.symbolName)
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(canAdjust ? value.formatted(.percent.precision(.fractionLength(0))) : "Unavailable")
                    .monospacedDigit()
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Slider(value: Binding(
                get: { controller.level(for: edge) },
                set: { controller.setLevel($0, for: edge) }
            ), in: 0...1)
            .tint(edge == .brightness ? .orbitAmber : .orbitBlue)
            .disabled(!canAdjust)
            .accessibilityLabel(edge.label)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct TrackpadIllustration: View {
    let controller: GestureController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var started = Date()
    @State private var pausedAt: Date?

    private enum Step { case left, right, mute, media, play }

    private var steps: [Step] {
        var sequence: [Step] = [.left, .right]
        if controller.quickMute { sequence.append(.mute) }
        if controller.mediaStrip {
            sequence.append(.media)
            if controller.tapToPlay { sequence.append(.play) }
        }
        return sequence
    }

    var body: some View {
        VStack(spacing: 10) {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || pausedAt != nil)) { context in
                let time = max(0, (pausedAt ?? context.date).timeIntervalSince(started)) / 3.6
                let step = reduceMotion ? .left : steps[Int(time) % steps.count]
                let phase = time.truncatingRemainder(dividingBy: 1)
                let progress = (1 - cos(2 * .pi * phase)) / 2
                HStack(spacing: 20) {
                    legend(.left, action: controller.left, active: step == .left)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    pad(step, progress: progress, phase: phase)
                    legend(.right, action: controller.right, active: step == .right)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .accessibilityHidden(true)
            HStack(spacing: 10) {
                if !reduceMotion {
                    Button {
                        if let pause = pausedAt {
                            started.addTimeInterval(Date().timeIntervalSince(pause))
                            pausedAt = nil
                        } else {
                            pausedAt = Date()
                        }
                    } label: {
                        Label(pausedAt == nil ? "Pause demo" : "Resume demo",
                              systemImage: pausedAt == nil ? "pause.fill" : "play.fill")
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                }
                Text(controller.bottomOnly ? "Start in the bottom quarter of either side." : "Start inside a colored edge.")
                    .foregroundStyle(.secondary)
            }
            .font(.caption)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Left edge controls \(controller.left.label). Right edge controls \(controller.right.label). Slide \(controller.flipVerticalEdges ? "down" : "up") to increase.")
    }

    private func legend(_ edge: Edge, action: EdgeAction, active: Bool) -> some View {
        let tint: Color = action == .brightness ? .orbitAmber : .orbitBlue
        return VStack(alignment: edge == .left ? .trailing : .leading, spacing: 6) {
            Text(edge.label).font(.caption).foregroundStyle(.secondary)
            Label(action.label, systemImage: action.symbolName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
            Text(controller.flipVerticalEdges ? "↓ Increase   ↑ Decrease" : "↑ Increase   ↓ Decrease")
                .font(.caption)
                .foregroundStyle(.secondary)
            Capsule().fill(tint.opacity(active && !reduceMotion ? 1 : 0.16))
                .frame(width: 36, height: 3)
        }
    }

    private func pad(_ step: Step, progress: Double, phase: Double) -> some View {
        let width = 252.0, height = 154.0
        let band = width * controller.edgeWidth
        let length = controller.bottomOnly ? height / 4 : height
        let left = step == .left
        let action = left ? controller.left : controller.right
        let tint: Color = action == .brightness ? .orbitAmber : .orbitBlue
        let tap = step == .mute || step == .play
        let key = controller.modifier == .none ? "One finger" : "Hold " + controller.modifier.label
        return ZStack {
            RoundedRectangle(cornerRadius: 20).fill(.primary.opacity(0.045))
            HStack(spacing: 0) {
                ForEach([Edge.left, .right], id: \.self) { side in
                    let target = side == .left ? controller.left : controller.right
                    let color: Color = target == .brightness ? .orbitAmber : .orbitBlue
                    if side == .right { Spacer() }
                    RoundedRectangle(cornerRadius: 14)
                        .fill(color.opacity(0.17))
                        .overlay {
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.caption.bold()).foregroundStyle(color)
                        }
                        .frame(width: band - 6, height: length - 6)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(3)
            if controller.mediaStrip {
                Capsule().fill(Color.orbitAccent.opacity(0.26))
                    .frame(width: width - 2 * band - 10, height: 12)
                    .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 7)
            }
            VStack(spacing: 6) {
                Text(key).font(.system(size: 11, weight: .bold))
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(.primary.opacity(0.09), in: .capsule)
                if reduceMotion {
                    Text("Slide vertically")
                } else if tap {
                    Text(step == .mute ? "Tap twice to mute" : "Tap twice to play/pause")
                } else if step == .media {
                    let next = (phase < 0.5) == controller.mediaStripReverse
                    Text((phase < 0.5 ? "→ " : "← ") + (next ? "Next" : "Previous"))
                } else {
                    Text(phase < 0.5 ? "↑ Slide up" : "↓ Slide down").foregroundStyle(tint)
                }
            }
            .font(.system(size: 11, weight: .medium))
            if !reduceMotion {
                let x = step == .mute ? width - 19 : step == .play ? width / 2 :
                    step == .media ? width * (0.34 + progress * 0.32) : left ? band / 2 : width - band / 2
                let y = step == .mute ? 18 : step == .play || step == .media ? height - 13 :
                    height - 9 - (length - 18) * progress
                // Two distinct contacts 250 ms apart, inside the engine’s double-tap window.
                let seconds = (phase * 3.6).truncatingRemainder(dividingBy: 1.8)
                let distance = min(abs(seconds - 0.45), abs(seconds - 0.70))
                let pulse = tap ? max(0, 1 - distance / 0.11) : 0
                let color: Color = step == .left || step == .right ? tint : .orbitAccent
                ZStack {
                    Circle().fill(color.opacity(0.28)).frame(width: 29, height: 29).scaleEffect(1 + pulse * 0.4)
                    Circle().fill(color).stroke(.white, lineWidth: 2)
                        .frame(width: 15, height: 15).scaleEffect(1 - pulse * 0.25)
                }
                .position(x: x, y: y)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.primary.opacity(0.18)))
    }
}

struct GestureKeyMenu: View {
    @Binding var key: ModifierRequirement
    var compact = false

    var body: some View {
        Menu {
            Picker("Activation key", selection: $key) {
                ForEach(ModifierRequirement.allCases) { option in
                    Text(option.keyTitle).tag(option)
                }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 6) {
                if !compact { Image(systemName: "keyboard") }
                Text(key == .none ? "No key" : "Hold \(key.keyTitle)")
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
            }
            .font(.system(size: compact ? 11 : 13, weight: .semibold))
            .fixedSize()
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .controlSize(compact ? .small : .large)
        .accessibilityLabel("Gesture activation key")
        .accessibilityValue(key.label)
        .help("Choose which key to hold while sliding along a trackpad edge")
    }
}
