import AVFoundation
import SwiftUI

private struct VideoSurface: NSViewRepresentable {
    let url: URL
    let framing: Framing
    let playing: Bool
    @Binding var position: Double
    @Binding var seek: Double?

    final class Coordinator {
        var observer: Any?
        var url: URL?
        var seeking = false
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> MovieView {
        let view = MovieView(frame: .zero)
        let coordinator = context.coordinator
        coordinator.observer = view.player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10),
                                                                    queue: .main) { time in
            if time.seconds.isFinite, !coordinator.seeking {
                DispatchQueue.main.async { position = time.seconds }
            }
        }
        return view
    }

    func updateNSView(_ view: MovieView, context: Context) {
        let coordinator = context.coordinator
        if coordinator.url != url {
            coordinator.url = url
            DispatchQueue.main.async { position = 0 }
        }
        view.show(url, framing: framing, playing: playing)
        if let time = seek, !coordinator.seeking {
            coordinator.seeking = true
            view.player.seek(to: CMTime(seconds: time, preferredTimescale: 600),
                             toleranceBefore: .zero, toleranceAfter: .zero) { _ in
                DispatchQueue.main.async {
                    coordinator.seeking = false
                    if seek == time { seek = nil }
                }
            }
        }
    }

    static func dismantleNSView(_ view: MovieView, coordinator: Coordinator) {
        if let observer = coordinator.observer { view.player.removeTimeObserver(observer) }
        view.stop()
    }
}

struct DriftPreview: View {
    @ObservedObject var model: DriftModel
    @State private var position = 0.0
    @State private var seek: Double?
    @State private var scrubbing: Double?
    var length: Double { model.selection.seconds }

    var body: some View {
        let elapsed = scrubbing ?? seek ?? position
        ZStack {
            VideoSurface(url: model.files.movie(model.selection), framing: model.framing,
                         playing: model.previewPlaying && model.previewVisible && scrubbing == nil,
                         position: $position, seek: $seek)
            LinearGradient(stops: [.init(color: .clear, location: 0.69),
                                   .init(color: .black.opacity(0.6), location: 1)],
                           startPoint: .top, endPoint: .bottom).allowsHitTesting(false)
            Color.clear.contentShape(Rectangle()).onTapGesture { model.previewPlaying.toggle() }
            VStack(alignment: .leading) {
                HStack(spacing: 7) {
                    Circle().fill(model.previewPlaying ? Color.mint : .white.opacity(0.7)).frame(width: 7, height: 7)
                    Text(model.previewPlaying ? "Live preview" : "Paused")
                        .font(.system(size: 12, weight: .medium))
                }
                .padding(.horizontal, 11).padding(.vertical, 6)
                .background(.black.opacity(0.36), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.12)))
                Spacer()
                HStack(spacing: 15) {
                    Button { model.previewPlaying.toggle() } label: {
                        Image(systemName: model.previewPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 14, weight: .bold))
                            .frame(width: 33, height: 33)
                            .background(.white.opacity(0.16), in: Circle())
                            .overlay(Circle().strokeBorder(.white.opacity(0.18)))
                    }
                    .keyboardShortcut(.space, modifiers: [])
                    .help(model.previewPlaying ? "Pause preview" : "Play preview")
                    timeline(elapsed)
                    HStack(spacing: 4) {
                        Text(Wallpaper.timestamp(min(length, elapsed)))
                        Text("/").foregroundStyle(.white.opacity(0.62))
                        Text(model.selection.duration)
                    }.font(.system(size: 12, weight: .medium)).monospacedDigit()
                    Button { model.expanded.toggle() } label: {
                        Image(systemName: model.expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 15, weight: .semibold)).frame(width: 23, height: 30)
                    }
                    .help(model.expanded ? "Close expanded preview" : "Expand preview")
                }
                .buttonStyle(.plain)
            }
            .padding(17)
        }
        .foregroundStyle(.white)
        .background(.black)
        .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(.white.opacity(0.11)))
        .onChange(of: model.selection.id) { seek = nil; scrubbing = nil }
    }

    private func timeline(_ elapsed: Double) -> some View {
        GeometryReader { geo in
            let progress = geo.size.width * min(1, max(0, elapsed / length))
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.33)).frame(height: 3)
                Capsule().fill(.white).frame(width: progress, height: 3)
                Circle().fill(.white).frame(width: 9, height: 9).offset(x: progress - 4.5)
            }
            .frame(width: geo.size.width, height: 24, alignment: .leading)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { event in
                    scrubbing = min(max(0, length - 0.04), max(0, event.location.x / geo.size.width * length))
                }
                .onEnded { _ in seek = scrubbing; scrubbing = nil })
        }
        .frame(height: 24)
        .accessibilityLabel("Playback position")
    }
}
