import AppKit
import AVFoundation

@MainActor
final class MovieView: NSView {
    let player = AVQueuePlayer()
    private let video = AVPlayerLayer()
    private var loop: AVPlayerLooper?
    private(set) var url: URL?
    var isReady: Bool { video.isReadyForDisplay }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        video.player = player
        layer?.addSublayer(video)
        player.isMuted = true
        player.volume = 0
        player.allowsExternalPlayback = false
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        video.frame = bounds
        CATransaction.commit()
    }

    func show(_ url: URL, framing: Framing, playing: Bool = true) {
        if video.videoGravity != framing.gravity { video.videoGravity = framing.gravity }
        if self.url != url {
            stop()
            self.url = url
            loop = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        }
        if playing && player.rate == 0 { player.play() }
        if !playing && player.rate != 0 { player.pause() }
    }

    func stop() {
        player.pause()
        loop?.disableLooping()
        loop = nil
        player.removeAllItems()
        url = nil
    }
}
