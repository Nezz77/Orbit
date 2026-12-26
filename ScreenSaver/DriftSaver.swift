import ScreenSaver

@objc(OrbitDriftSaver)
final class OrbitDriftSaver: ScreenSaverView {
    private let movie = MovieView(frame: .zero)
    var storage = Storage.standard

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    private func configure() {
        animationTimeInterval = 1
        movie.frame = bounds
        movie.autoresizingMask = [.width, .height]
        addSubview(movie)
        // Some releases dismiss the full-screen host without calling stopAnimation.
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(dismissed), name: .init("com.apple.screensaver.willstop"), object: nil)
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(refresh), name: .init("com.nezz77.orbit.drift.selectionChanged"), object: nil)
    }

    override func startAnimation() {
        super.startAnimation()
        loadWallpaper()
    }

    @objc private func refresh() {
        if isAnimating { loadWallpaper() }
    }

    private func loadWallpaper() {
        guard let library = try? storage.read(), let choice = library.lock,
              let item = library.item(choice.id),
              FileManager.default.isReadableFile(atPath: storage.lockMovie(item).path) else {
            movie.stop()
            return
        }
        movie.show(storage.lockMovie(item), framing: choice.framing)
    }

    @objc private func dismissed() {
        if !isPreview { stopAnimation() }
    }

    override func stopAnimation() {
        movie.stop()
        super.stopAnimation()
    }
}
