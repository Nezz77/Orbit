import SwiftUI

struct GesturesView: View {
    @Environment(\.workspaceSize) private var size
    @Bindable var controller: GestureController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        WorkspaceScroll {
            WorkspaceHeader(
                title: "Trackpad",
                subtitle: controller.modifier == .none
                    ? "Slide one finger along either trackpad edge. No key needed."
                    : "Hold \(controller.modifier.label) and slide one finger along either trackpad edge."
            ) {
                OrbitWrap(spacing: 16) {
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
                        .tint(nil)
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
                    OrbitStack(below: 920) {
                        VStack(alignment: .leading, spacing: 4) {
                            OrbitSectionTitle(title: "Edge controls")
                            Text("Start a slide anywhere in a colored area.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        OrbitWrap(spacing: 10) {
                            if controller.enabled && controller.isRunning {
                                Label(controller.activeSlide?.label ?? (controller.hasReceivedTouch ? "Touch detected" : "Waiting for touch"),
                                      systemImage: controller.hasReceivedTouch ? "checkmark.circle.fill" : "hand.point.up.left")
                                    .font(.caption)
                                    .foregroundStyle(controller.hasReceivedTouch ? Color.orbitMint : .secondary)
                                Button("Reconnect") { controller.startTrackpadIfEnabled() }
                                    .buttonStyle(.glass)
                                    .tint(nil)
                            }
                            Toggle("Link sides", isOn: Binding(
                                get: { controller.areas.linked },
                                set: { controller.areas.setLinked($0) }
                            ))
                            .toggleStyle(OrbitSwitch())
                            .help("Adjust both sides together. Linking copies the left area to the right.")
                            Button { controller.swapped.toggle() } label: {
                                Label {
                                    Text("Swap Sides")
                                } icon: {
                                    Image(systemName: "arrow.left.arrow.right")
                                        .rotationEffect(.degrees(controller.swapped && !reduceMotion ? 180 : 0))
                                        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: controller.swapped)
                                }
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.capsule)
                            .tint(nil)
                        }
                    }
                    TrackpadIllustration(controller: controller)
                    Divider()
                    OrbitStack(below: 510, spacing: 24) {
                        levelControl(controller.left)
                        levelControl(controller.right)
                    }
                }
            }

            OrbitCard {
                VStack(alignment: .leading, spacing: 13) {
                    OrbitSectionTitle(title: "Gesture settings")
                    OrbitStack(below: 900) {
                        Label("Hold to activate", systemImage: "keyboard")
                            .font(.system(size: 13, weight: .medium))
                            .fixedSize()
                        if size.width < 720 {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 8) {
                                ForEach(ModifierRequirement.allCases) { option in
                                    let selected = controller.modifier == option
                                    Button {
                                        controller.modifier = option
                                    } label: {
                                        HStack(spacing: 4) {
                                            if selected { Image(systemName: "checkmark").accessibilityHidden(true) }
                                            Text(option.keyTitle).lineLimit(1)
                                        }
                                        .font(.system(size: 12, weight: .medium))
                                        .frame(maxWidth: .infinity, minHeight: 22)
                                    }
                                    .buttonStyle(.glass)
                                    .tint(selected ? .indigo : nil)
                                    .accessibilityAddTraits(selected ? .isSelected : [])
                                }
                            }
                        } else {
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
                    }
                    Divider()
                    OrbitStack(below: 750, spacing: 25, alignment: .top) {
                        VStack(alignment: .leading, spacing: 10) {
                            Slider(value: $controller.sensitivity, in: 0.5...2.0, step: 0.1) {
                                Text("Sensitivity \(controller.sensitivity.formatted(.number.precision(.fractionLength(1))))×")
                                    .monospacedDigit()
                                    .frame(width: 112, alignment: .leading)
                            }
                            Toggle("Flip vertical slide direction", isOn: $controller.flipVerticalEdges)
                            Toggle("Freeze pointer while sliding", isOn: $controller.freezePointer)
                            Toggle("Quarter-step movement", isOn: $controller.precise)
                            Toggle("Fine control with modifiers", isOn: $controller.fineControlWithModifiers)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 10) {
                            Toggle("Haptic feedback", isOn: $controller.haptics)
                            if controller.haptics {
                                OrbitPicker("Haptic strength", selection: $controller.hapticStrength)
                            }
                            Toggle("Show Liquid Glass HUD", isOn: $controller.showHUD)
                            Toggle("Double-tap top-right to mute", isOn: $controller.quickMute)
                            Toggle("Bottom edge media controls", isOn: $controller.mediaStrip)
                            if controller.mediaStrip {
                                Slider(value: $controller.areas.mediaStripHeight, in: GestureAreas.mediaHeightRange, step: 0.01) {
                                    Text("Strip height \(controller.areas.mediaStripHeight.formatted(.percent))")
                                        .monospacedDigit()
                                }
                                Toggle("Reverse media strip direction", isOn: $controller.mediaStripReverse)
                                Toggle("Double-tap bottom edge to play/pause", isOn: $controller.tapToPlay)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if controller.mediaStrip && !controller.hasAccessibility {
                        Button("Allow Accessibility for Media Keys…") { controller.requestAccessibility() }
                            .buttonStyle(.glass)
                            .tint(nil)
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
    @Environment(\.workspaceSize) private var size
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
            if size.width < 850 {
                demo
                OrbitStack(below: 525, spacing: 20) {
                    areaControls(.left, action: controller.left)
                    areaControls(.right, action: controller.right)
                }
            } else {
                HStack(spacing: 20) {
                    areaControls(.left, action: controller.left)
                    demo
                    areaControls(.right, action: controller.right)
                }
            }
            OrbitWrap(spacing: 8, rowSpacing: 8) {
                Text("Both edges")
                    .foregroundStyle(.secondary)
                heightButton("Bottom quarter only", height: 0.25)
                heightButton("Bottom half", height: 0.5)
                heightButton("Full height", height: 1)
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
                    .buttonBorderShape(.capsule)
                    .tint(nil)
                    .controlSize(.small)
                }
            }
            .font(.caption)
            .controlSize(.small)
        }
        .accessibilityElement(children: .contain)
    }

    private var demo: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || pausedAt != nil)) { context in
            let time = max(0, (pausedAt ?? context.date).timeIntervalSince(started)) / 3.6
            let step = reduceMotion ? .left : steps[Int(time) % steps.count]
            let phase = time.truncatingRemainder(dividingBy: 1)
            let progress = (1 - cos(2 * .pi * phase)) / 2
            pad(step, progress: progress, phase: phase)
        }
        .accessibilityHidden(true)
    }

    private func heightButton(_ title: String, height: Double) -> some View {
        let geometry = controller.areas.geometry
        let selected = geometry.left.height == height && geometry.right.height == height
        return Button {
            controller.areas.setBothHeights(height)
        } label: {
            Text(title)
                .padding(.leading, selected ? 14 : 7)
                .padding(.trailing, selected ? 0 : 7)
                .overlay(alignment: .leading) {
                    Image(systemName: "checkmark")
                        .opacity(selected ? 1 : 0)
                        .accessibilityHidden(true)
                }
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .tint(selected ? .indigo : nil)
        .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: selected)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help("Set both starting areas to \(height.formatted(.percent)) of the trackpad height, measured from the bottom.")
    }

    private func areaControls(_ edge: Edge, action: EdgeAction) -> some View {
        let tint: Color = action == .brightness ? .orbitAmber : .orbitBlue
        let area = edge == .left ? controller.areas.geometry.left : controller.areas.geometry.right
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(action.label, systemImage: action.symbolName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tint)
                Spacer()
                Text(edge.label).font(.caption).foregroundStyle(.secondary)
            }
            areaSlider("Height", edge: edge, value: area.height, range: EdgeArea.heightRange, step: 0.05) { height in
                controller.areas.setArea(EdgeArea(width: area.width, height: height), for: edge)
            }
            areaSlider("Width", edge: edge, value: area.width, range: EdgeArea.widthRange, step: 0.01) { width in
                controller.areas.setArea(EdgeArea(width: width, height: area.height), for: edge)
            }
            Text(controller.flipVerticalEdges ? "↓ Increase   ↑ Decrease" : "↑ Increase   ↓ Decrease")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .tint(tint)
        .frame(maxWidth: size.width < 850 ? .infinity : 350)
        .frame(maxWidth: .infinity)
    }

    private func areaSlider(_ title: String, edge: Edge, value: Double, range: ClosedRange<Double>,
                            step: Double, update: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 8) {
            Text(title).frame(width: 40, alignment: .leading).accessibilityHidden(true)
            Slider(value: Binding(get: { value }, set: { update(($0 * 100).rounded() / 100) }),
                   in: range, step: step)
                .accessibilityLabel("\(edge.label) \(title.lowercased())")
                .accessibilityValue(value.formatted(.percent))
            Text(value.formatted(.percent))
                .monospacedDigit()
                .frame(width: 36, alignment: .trailing)
                .accessibilityHidden(true)
        }
        .font(.callout)
    }

    private func pad(_ step: Step, progress: Double, phase: Double) -> some View {
        let width = 252.0, height = 154.0
        let geometry = controller.areas.geometry
        let middleWidth = width * (1 - geometry.left.width - geometry.right.width)
        let middleOffset = width * (geometry.left.width - geometry.right.width) / 2
        let stripHeight = height * geometry.mediaStripHeight
        let left = step == .left
        let area = left ? geometry.left : geometry.right
        let band = width * area.width
        let length = height * area.height
        let action = left ? controller.left : controller.right
        let tint: Color = action == .brightness ? .orbitAmber : .orbitBlue
        let tap = step == .mute || step == .play
        let key = controller.modifier == .none ? "One finger" : "Hold " + controller.modifier.label
        return ZStack {
            RoundedRectangle(cornerRadius: 20).fill(.primary.opacity(0.045))
            HStack(alignment: .bottom, spacing: 0) {
                ForEach([Edge.left, .right], id: \.self) { side in
                    let zone = side == .left ? geometry.left : geometry.right
                    let target = side == .left ? controller.left : controller.right
                    let color: Color = target == .brightness ? .orbitAmber : .orbitBlue
                    if side == .right { Spacer() }
                    RoundedRectangle(cornerRadius: 14)
                        .fill(color.opacity(0.17))
                        .overlay {
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.system(size: zone.height < 0.15 ? 8 : 11, weight: .bold))
                                .foregroundStyle(color)
                        }
                        .frame(width: width * zone.width - 6, height: height * zone.height - 6)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(3)
            if controller.mediaStrip {
                RoundedRectangle(cornerRadius: 10).fill(Color.orbitAccent.opacity(0.26))
                    .frame(width: middleWidth - 6, height: stripHeight - 6)
                    .offset(x: middleOffset)
                    .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 3)
            }
            VStack(spacing: 6) {
                Text(key).font(.system(size: 11, weight: .bold))
                    .lineLimit(1).minimumScaleFactor(0.72)
                    .padding(.horizontal, 5).padding(.vertical, 4)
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
            .multilineTextAlignment(.center)
            .frame(width: middleWidth)
            .offset(x: middleOffset)
            if !reduceMotion {
                let mediaCenter = width / 2 + middleOffset
                let swipe = min(width * 0.32, middleWidth - 28)
                let x = step == .mute ? width - 19 : step == .play ? mediaCenter :
                    step == .media ? mediaCenter + (progress - 0.5) * swipe : left ? band / 2 : width - band / 2
                let bottomInset = min(10, length * 0.6)
                let topInset = min(10, length * 0.12)
                let y = step == .mute ? 18 : step == .play || step == .media ? height - stripHeight / 2 :
                    height - bottomInset - (length - bottomInset - topInset) * progress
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
        OrbitChoiceButton(title: "Gesture activation key", selection: $key,
                          options: ModifierRequirement.allCases, name: \.keyTitle) {
            HStack(spacing: 6) {
                if !compact { Image(systemName: "keyboard") }
                Text(key == .none ? "No key" : "Hold \(key.keyTitle)")
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
            }
            .font(.system(size: compact ? 11 : 13, weight: .semibold))
            .fixedSize()
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .tint(nil)
        .controlSize(compact ? .small : .large)
        .accessibilityLabel("Gesture activation key")
        .accessibilityValue(key.label)
        .help("Choose which key to hold while sliding along a trackpad edge")
    }
}
