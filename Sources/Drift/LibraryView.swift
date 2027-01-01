import SwiftUI

struct LibraryView: View {
    @ObservedObject var model: DriftModel
    var columns: Int

    var body: some View {
        VStack(spacing: 17) {
            OrbitStack(below: 530, spacing: 10) {
                HStack(spacing: 10) {
                    Text("Library").font(.system(size: 21, weight: .semibold))
                    Text("\(model.visible.count)").font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.soft).padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.raised, in: Capsule())
                    Spacer()
                }
                HStack(spacing: 2) {
                    ForEach(CollectionFilter.allCases, id: \.self) { filter in
                        let chosen = filter == model.filter
                        Button { model.filter = filter } label: {
                            HStack(spacing: 6) {
                                if filter == .favorites { Image(systemName: "heart").font(.system(size: 11, weight: .medium)) }
                                Text(filter.rawValue)
                            }
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(chosen ? .white : Color.soft)
                            .padding(.horizontal, 14).frame(height: 27)
                            .background(chosen ? Color.white.opacity(0.107) : .clear, in: Capsule())
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(chosen ? .isSelected : [])
                    }
                }
                .padding(3).background(.white.opacity(0.04), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.line))
            }
            if model.visible.isEmpty {
                let imports = model.filter == .imported
                VStack(spacing: 9) {
                    Image(systemName: imports ? "square.and.arrow.down" : "heart").font(.title2)
                    Text(imports ? "Drop a video or animated image here" : "Click the heart on a wallpaper to save it here")
                        .foregroundStyle(Color.soft)
                    Button(imports ? "Import Wallpaper" : "Browse Library") {
                        if imports { model.openPicker() } else { model.filter = .all }
                    }.buttonStyle(.plain).foregroundStyle(Color.lavender)
                }
                .frame(maxWidth: .infinity, minHeight: 139)
                .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Color.line, style: .init(lineWidth: 1.5, dash: [6, 4])))
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 10), spacing: 18), count: columns),
                          spacing: 19) {
                    ForEach(model.visible) { item in
                        Thumbnail(model: model, item: item)
                    }
                }
            }
        }
    }
}

private struct Thumbnail: View {
    @ObservedObject var model: DriftModel
    let item: Wallpaper
    @State private var hovered = false
    @State private var thumbnail: NSImage?
    private var chosen: Bool { model.selection.id == item.id }
    var body: some View {
        Button { model.select(item) } label: {
            VStack(alignment: .leading, spacing: 10) {
                Color.raised
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay {
                        if let thumbnail { Image(nsImage: thumbnail).resizable().scaledToFill() }
                        else { Image(systemName: "film").foregroundStyle(Color.soft) }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        Text(item.duration).font(.system(size: 11, weight: .medium)).monospacedDigit()
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(.black.opacity(0.52), in: RoundedRectangle(cornerRadius: 5))
                            .padding(8)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(.white.opacity(hovered ? 0.36 : 0.10))
                        if chosen {
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .strokeBorder(Color.lavender, lineWidth: 2).padding(-4)
                        }
                    }
                HStack(spacing: 6) {
                    Text(item.name).font(.system(size: 14, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 1)
                    if model.library.desktop?.id == item.id { Image(systemName: "desktopcomputer") }
                    if model.library.lock?.id == item.id { Image(systemName: "lock") }
                }
                .foregroundStyle(chosen ? Color.lavender : .white.opacity(0.92))
                .padding(.horizontal, 2)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            if hovered || model.library.favorites.contains(item.id) {
                Heart(model: model, item: item, size: 14).background(.black.opacity(0.44), in: Circle()).padding(7)
            }
        }
        .modifier(VelocityTilt())
        .contextMenu {
            Button("Preview") { model.select(item); model.expanded = true }
            Button(model.library.favorites.contains(item.id) ? "Remove from Favorites" : "Add to Favorites") {
                model.favorite(item)
            }
            if !item.original {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([model.files.movie(item)]) }
                Divider()
                Button("Remove from Library…", role: .destructive) { model.pendingRemoval = item }
            }
        }
        .onHover { hovered = $0 }
        .onAppear { thumbnail = NSImage(contentsOf: model.files.thumbnail(item)) }
        .help(item.name)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// Use pointer speed for the impulse, then settle even if the pointer stops on the card.
private struct VelocityTilt: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var last: (point: CGPoint, time: TimeInterval)?
    @State private var tilt = CGSize.zero

    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees(reduced ? 0 : tilt.width), axis: (0, 1, 0))
            .rotation3DEffect(.degrees(reduced ? 0 : -tilt.height), axis: (1, 0, 0))
            .animation(.spring(duration: 0.24, bounce: 0.12), value: tilt)
            .onContinuousHover(coordinateSpace: .global) { phase in
                guard !reduced, case .active(let point) = phase else {
                    last = nil
                    tilt = .zero
                    return
                }
                let now = ProcessInfo.processInfo.systemUptime
                if let last {
                    let dt = max(0.008, now - last.time)
                    func angle(_ distance: CGFloat) -> CGFloat {
                        max(-4, min(4, distance / dt / 280))
                    }
                    tilt = CGSize(width: angle(point.x - last.point.x), height: angle(point.y - last.point.y))
                }
                last = (point, now)
            }
            .task(id: last?.time) {
                guard last != nil else { return }
                do { try await Task.sleep(for: .milliseconds(90)) } catch { return }
                tilt = .zero
            }
    }
}
