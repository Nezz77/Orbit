import SwiftUI

struct OrbitSwitch: ToggleStyle {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        if opaque || contrast == .increased || configuration.isMixed {
            Toggle(configuration).toggleStyle(.switch)
        } else {
            Button { configuration.isOn.toggle() } label: { configuration.label }
                .buttonStyle(SwitchButtonStyle(isOn: configuration.$isOn))
                .accessibilityRepresentation { Toggle(configuration).toggleStyle(.switch) }
        }
    }
}

private struct SwitchButtonStyle: ButtonStyle {
    @Binding var isOn: Bool
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.label
            SwitchTrack(isOn: $isOn, pressed: configuration.isPressed)
        }
        .contentShape(.rect)
        .opacity(enabled ? 1 : 0.45)
    }
}

private struct SwitchTrack: View {
    @Binding var isOn: Bool
    let pressed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var scheme
    @Environment(\.layoutDirection) private var direction
    @Environment(\.controlSize) private var size
    @Environment(\.isEnabled) private var enabled
    @GestureState private var drag: CGFloat?
    // GestureState can reset before onEnded. Remember an out-and-back drag
    // separately so releasing at the starting point doesn't count as a click.
    @State private var moved = false

    private var height: CGFloat {
        switch size {
        case .mini: 16
        case .small: 20
        case .large, .extraLarge: 28
        default: 24
        }
    }

    var body: some View {
        let width = (height * 2.25).rounded()
        let restingWidth = (height * 1.33).rounded()
        let held = !reduced && (pressed || drag != nil)
        let thumbWidth = restingWidth + (held ? 4 : 0)
        let position = drag ?? (isOn ? 1.0 : 0.0)
        let travel = width - restingWidth - 4

        // Keep the track and hit target still. Only the glass thumb stretches and moves.
        Capsule()
            .fill(.primary.opacity(scheme == .light ? 0.18 : 0.08))
            .glassEffect(.regular, in: .capsule)
            .overlay { Capsule().fill(Color.indigo.gradient).opacity(position * 0.85) }
            .overlay(alignment: .leading) {
                Color.clear
                    .frame(width: thumbWidth, height: height - (held ? 2 : 4))
                    .glassEffect(.regular.tint(.white.opacity(held ? 0.38 : 0.72)).interactive(!reduced && enabled),
                                 in: .capsule)
                    .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                    .padding(.leading, 2 + (width - thumbWidth - 4) * position)
            }
            .frame(width: width, height: height)
            .animation(reduced || drag != nil ? nil : .spring(duration: 0.32, bounce: 0.08), value: position)
            .animation(reduced ? nil : .smooth(duration: 0.16), value: held)
            .contentShape(.rect)
            .highPriorityGesture(slide(travel: travel), isEnabled: enabled)
            .onChange(of: drag == nil) { _, ended in
                if ended { moved = false }
            }
    }

    private func slide(travel: CGFloat) -> some Gesture {
        func position(_ translation: CGFloat) -> CGFloat {
            let delta = direction == .rightToLeft ? -translation : translation
            return min(1, max(0, (isOn ? 1 : 0) + delta / travel))
        }
        return DragGesture(minimumDistance: 0)
            .updating($drag) { value, progress, _ in
                progress = position(value.translation.width)
            }
            .onChanged { value in
                if !moved && abs(value.translation.width) >= 3 { moved = true }
            }
            .onEnded { value in
                defer { moved = false }
                guard abs(value.translation.height) < height else { return }
                let distance = value.translation.width
                // A press toggles once. A drag commits only on release, so linked
                // settings never change while the thumb is passing the midpoint.
                let next = moved || abs(distance) >= 3 ? position(distance) >= 0.5 : !isOn
                if next != isOn { isOn = next }
            }
    }
}

/// The hover target stays fixed while the button moves toward the pointer.
struct MagneticButton: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.isEnabled) private var enabled
    @State private var offset = CGSize.zero
    @State private var size = CGSize.zero

    func body(content: Content) -> some View {
        content
            .offset(reduced || !enabled ? .zero : offset)
            .animation(.spring(duration: 0.2, bounce: 0.18), value: offset)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .onContinuousHover { phase in
                guard case .active(let point) = phase, enabled, !reduced else {
                    offset = .zero
                    return
                }
                offset = CGSize(width: (point.x / max(1, size.width) - 0.5) * 7,
                                height: (point.y / max(1, size.height) - 0.5) * 5)
            }
    }
}

struct TransferSearch: View {
    @Binding var query: String
    var width: CGFloat = 185
    @State private var expanded = false
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        HStack(spacing: 5) {
            Button {
                if expanded { focused = true } else { expanded = true }
            } label: {
                Image(systemName: "magnifyingglass").frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("f", modifiers: .command)
            .accessibilityLabel("Search downloads")
            .help("Search downloads (⌘F)")
            if expanded || !query.isEmpty {
                TextField("Search downloads", text: $query)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onAppear { DispatchQueue.main.async { focused = true } }
                    .onExitCommand { close() }
                Button(action: close) {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear and close search")
            }
        }
        .frame(width: expanded || !query.isEmpty ? width : 24, alignment: .leading)
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .glassEffect(.regular, in: .capsule)
        .animation(reduced ? nil : .spring(duration: 0.27, bounce: 0.08), value: expanded)
        .onChange(of: focused) { _, active in
            if !active && query.isEmpty { expanded = false }
        }
    }

    private func close() {
        query = ""
        focused = false
        expanded = false
    }
}
