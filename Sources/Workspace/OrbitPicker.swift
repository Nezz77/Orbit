import SwiftUI

/// Keep the choices anchored to their button. A native pop-up menu creates a
/// separate glass window that AppKit tries to make key on some macOS builds.
struct OrbitChoiceButton<Value: Hashable, Label: View>: View {
    let title: String
    @Binding var selection: Value
    let options: [Value]
    let name: (Value) -> String
    @ViewBuilder var label: () -> Label
    @State private var presented = false

    var body: some View {
        Button { presented.toggle() } label: { label() }
            .accessibilityLabel(title)
            .accessibilityValue(name(selection))
            .popover(isPresented: $presented, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
                Picker(title, selection: Binding(
                    get: { selection },
                    set: { choice in
                        presented = false
                        selection = choice
                    }
                )) {
                    ForEach(options, id: \.self) { option in
                        Text(name(option)).tag(option)
                    }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                .controlSize(.regular)
                .font(.body)
                .fixedSize()
                .padding(14)
                .onExitCommand { presented = false }
            }
    }
}

struct OrbitPicker<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [Value]
    let showsLabel: Bool
    let name: (Value) -> String

    init(_ title: String, selection: Binding<Value>, options: [Value], showsLabel: Bool = true,
         name: @escaping (Value) -> String) {
        self.title = title
        _selection = selection
        self.options = options
        self.showsLabel = showsLabel
        self.name = name
    }

    init(_ title: String, selection: Binding<Value>, showsLabel: Bool = true)
    where Value: CaseIterable & RawRepresentable, Value.RawValue == String {
        self.init(title, selection: selection, options: Array(Value.allCases), showsLabel: showsLabel, name: \.rawValue)
    }

    var body: some View {
        HStack(spacing: 8) {
            if showsLabel { Text(title).accessibilityHidden(true) }
            OrbitChoiceButton(title: title, selection: $selection, options: options, name: name) {
                HStack(spacing: 8) {
                    Text(name(selection)).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(Color.orbitAccent)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            // Keep the accent on the label and chevrons only, even in a tinted window.
            .tint(nil)
        }
    }
}
