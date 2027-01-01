import AppKit
import SwiftUI

struct CleanupView: View {
    @Bindable var model: CleanupModel
    @State private var confirming = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        WorkspaceScroll {
            WorkspaceHeader(title: "Cleanup", subtitle: "Review caches, logs, and build files before moving them to Trash.") {
                Button { model.scan() } label: {
                    HStack(spacing: 6) {
                        if model.scanning {
                            ProgressView().controlSize(.small)
                            Text("Scanning…")
                        } else {
                            Label(model.hasScanned ? "Scan Again" : "Scan Storage", systemImage: "magnifyingglass")
                        }
                    }
                    .animation(reduced ? nil : .easeInOut(duration: 0.2), value: model.scanning)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .modifier(MagneticButton())
                .disabled(model.scanning || model.cleaning)
            }

            if let message = model.scanNotice {
                Label(message, systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .foregroundStyle(Color.orbitAmber)
            }
            if let message = model.resultNotice {
                Label(message, systemImage: "checkmark.circle")
                    .font(.callout)
                    .foregroundStyle(Color.orbitMint)
            }
            if !model.failures.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(model.failures.enumerated()), id: \.offset) { _, message in
                        Label(message, systemImage: "exclamationmark.circle")
                    }
                }
                .font(.callout)
                .foregroundStyle(Color.orbitAmber)
            }

            Group {
                if model.scanning {
                    ScanSkeleton()
                } else {
                    scanResults
                }
            }
            .animation(reduced ? nil : .easeOut(duration: 0.22), value: model.scanning)
        }
        .sheet(isPresented: $confirming) {
            TrashConfirmation(model: model)
        }
    }

    @ViewBuilder
    private var scanResults: some View {
        if !model.hasScanned {
            OrbitCard {
                OrbitEmptyState(
                    symbol: "internaldrive", title: "Ready to scan",
                    message: "Orbit checks app caches, user logs, Xcode DerivedData, Homebrew, and npm.",
                    tint: .orbitMint
                )
            }
        } else if model.items.isEmpty {
            OrbitCard {
                OrbitEmptyState(symbol: "checkmark.seal", title: "No cleanup items found",
                                message: "Scan again after your apps rebuild their caches.", tint: .orbitMint)
            }
        } else {
            summary
            results
        }
    }

    private var summary: some View {
        OrbitStack(below: 690, spacing: 17) {
            HStack(spacing: 12) {
                OrbitIcon(name: "internaldrive", color: .orbitMint)
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(formattedSize(model.scanBytes)) found")
                        .font(.system(size: 17, weight: .semibold))
                    Text("\(model.selection.count.formatted()) selected · \(formattedSize(model.selectedBytes))")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer()
                if model.cleaning { ProgressView().controlSize(.small) }
            }
            HStack(spacing: 12) {
                Toggle("Dry run", isOn: $model.dryRun)
                    .toggleStyle(OrbitSwitch())
                Button(model.dryRun ? "Preview Cleanup…" : "Move to Trash…", systemImage: model.dryRun ? "eye" : "trash") {
                    if model.dryRun {
                        model.moveSelectionToTrash()
                    } else {
                        confirming = true
                    }
                }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                    .disabled(model.selection.isEmpty || model.cleaning)
            }
        }
        .padding(13)
        .glassEffect(.regular, in: .rect(cornerRadius: 17))
    }

    private var results: some View {
        VStack(alignment: .leading, spacing: 10) {
            OrbitStack(below: 600, spacing: 12) {
                OrbitPicker("Filter cleanup by category", selection: $model.category,
                            options: [nil] + CleanupCategory.allCases.map(Optional.some), showsLabel: false) {
                    $0?.rawValue ?? "All categories"
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 8) {
                    if !model.visibleItems.isEmpty {
                        Button("Select Visible") { model.selection.formUnion(model.visibleItems.map(\.id)) }
                            .buttonStyle(.glass)
                    }
                    if !model.selection.isEmpty {
                        Button("Clear Selection") { model.selection.removeAll() }
                            .buttonStyle(.glass)
                    }
                }
            }
            .disabled(model.cleaning)

            if model.visibleItems.isEmpty {
                OrbitCard {
                    Text("No items in this category.")
                        .foregroundStyle(.secondary)
                }
            }

            LazyVStack(spacing: 7) {
                ForEach(model.visibleItems) { item in
                    OrbitCard(padding: 11) {
                        HStack(spacing: 11) {
                            Toggle(isOn: Binding(get: { model.selection.contains(item.id) }, set: { _ in model.toggle(item) })) {
                                HStack(spacing: 10) {
                                    OrbitIcon(name: item.category.icon, color: .orbitMint, size: 28)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                                        Text(item.category.rawValue).font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .toggleStyle(.checkbox)
                            .disabled(model.cleaning)
                            Spacer()
                            Text(formattedSize(item.bytes))
                                .font(.system(size: 12, weight: .medium))
                                .monospacedDigit()
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([item.url])
                            } label: {
                                Image(systemName: "folder")
                            }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.circle)
                            .accessibilityLabel("Reveal \(item.name) in Finder")
                            .help(item.url.path)
                        }
                    }
                }
            }
        }
    }

}

private func formattedSize(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

private struct ScanSkeleton: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var glowing = false

    var body: some View {
        VStack(spacing: 8) {
            ForEach(0..<4) { row in
                OrbitCard(padding: 12) {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 8).frame(width: 30, height: 30)
                        VStack(alignment: .leading, spacing: 6) {
                            Capsule().frame(width: CGFloat(150 + row % 3 * 40), height: 10)
                            Capsule().frame(width: 92, height: 7)
                        }
                        Spacer()
                        Capsule().frame(width: 60, height: 10)
                    }
                    .foregroundStyle(.secondary.opacity(glowing && !reduced ? 0.3 : 0.13))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Scanning storage")
        .onAppear {
            if !reduced { withAnimation(.easeInOut(duration: 0.75).repeatForever()) { glowing = true } }
        }
    }
}

private struct TrashConfirmation: View {
    let model: CleanupModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var holding = false
    @State private var submitted = false
    private let duration = 0.9

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Move \(model.selection.count) \(model.selection.count == 1 ? "item" : "items") to Trash?")
                .font(.headline)
            Text("The selection uses about \(formattedSize(model.selectedBytes)). Files stay in Trash until you empty it.")
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Text(holding ? "Keep holding…" : "Hold to move to Trash")
                    .font(.callout.bold())
                    .frame(width: 180, height: 34)
                    .background(alignment: .leading) {
                        Rectangle().fill(.red.opacity(0.4))
                            .scaleEffect(x: holding ? 1 : 0, anchor: .leading)
                            .animation(holding && !reduced ? .linear(duration: duration) : nil, value: holding)
                    }
                    .background(.red.opacity(0.14), in: Capsule())
                    .clipShape(Capsule())
                    .contentShape(Capsule())
                    .onLongPressGesture(minimumDuration: duration, maximumDistance: 15,
                                        perform: submit, onPressingChanged: { holding = $0 })
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { submit() }
            }
            Text("Release early to cancel. Press ⌘↩ to confirm with the keyboard.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(width: 380)
        .focusable()
        .onKeyPress(keys: [.return], phases: .down) { key in
            guard key.modifiers.contains(.command) else { return .ignored }
            submit()
            return .handled
        }
    }

    private func submit() {
        guard !submitted, !model.dryRun, !model.selection.isEmpty else { return }
        submitted = true
        model.moveSelectionToTrash()
        dismiss()
    }
}
