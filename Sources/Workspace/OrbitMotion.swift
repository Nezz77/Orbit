import SwiftUI

/// Keep the system switch's keyboard and accessibility behavior.
struct OrbitSwitch: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.label
                .contentShape(Rectangle())
                .onTapGesture { configuration.isOn.toggle() }
                .accessibilityHidden(true)
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .labelsHidden()
                .toggleStyle(.switch)
                .keyframeAnimator(initialValue: 1.0, trigger: configuration.isOn) { [reduced] view, scale in
                    view.scaleEffect(x: reduced ? 1 : scale, y: reduced ? 1 : 1 / scale)
                } keyframes: { _ in
                    LinearKeyframe(1.12, duration: 0.08)
                    SpringKeyframe(1, duration: 0.26, spring: .bouncy)
                }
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
