import SwiftUI

struct DriftMenu: View {
    @ObservedObject var model: DriftModel
    let open: () -> Void

    var body: some View {
        Button("Drift Wallpapers…", action: open)
        if model.library.desktop != nil {
            Button(model.paused ? "Resume Wallpaper" : "Pause Wallpaper") {
                model.paused.toggle()
            }
            Button("Restore System Desktop") {
                if !model.reset(.desktop) { open() }
            }
        }
    }
}

struct DriftCard: View {
    @ObservedObject var model: DriftModel
    let open: () -> Void

    var body: some View {
        OrbitCard(padding: 15) {
            OrbitStack(below: 740, spacing: 12) {
                VStack(alignment: .leading, spacing: 9) {
                    Label("Drift", systemImage: WorkspacePage.drift.icon)
                        .font(.headline)
                    Text(model.library.item(model.library.desktop?.id)?.name ?? "Live wallpapers")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    HStack {
                        Button("Open library", action: open)
                        if model.library.desktop != nil {
                            Button(model.paused ? "Resume" : "Pause") { model.paused.toggle() }
                        }
                    }
                    .buttonStyle(.glass)
                    .controlSize(.small)
                }
                .frame(width: 190, alignment: .leading)
                HStack(spacing: 10) {
                    ForEach(Wallpaper.collection) { item in
                        Button {
                            model.filter = .all
                            model.expanded = false
                            model.select(item)
                            open()
                        } label: {
                            Color.black
                                .frame(height: 93)
                                .overlay {
                                    if let image = NSImage(contentsOf: model.files.thumbnail(item)) {
                                        Image(nsImage: image).resizable().scaledToFill()
                                    }
                                }
                                .overlay(LinearGradient(colors: [.clear, .black.opacity(0.7)],
                                                        startPoint: .center, endPoint: .bottom))
                                .overlay(alignment: .bottomLeading) {
                                    Text(item.name).font(.caption.bold()).foregroundStyle(.white).padding(9)
                                }
                                .clipShape(.rect(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Preview \(item.name)")
                        .help("Preview \(item.name)")
                    }
                }
            }
        }
    }
}
