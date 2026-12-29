import CoreGraphics

/// The three usable edges of the trackpad, in normalised coordinates where
/// `x` goes left → right and `y` goes bottom → top (see `TrackpadMonitor`).
public enum Edge: String, Codable, CaseIterable, Sendable {
    case left
    case right
    case bottom

    public var label: String {
        switch self {
        case .left: return "Left edge"
        case .right: return "Right edge"
        case .bottom: return "Bottom edge"
        }
    }
}

/// Fractions of the entire pad, measured from a bottom corner.
public struct EdgeArea: Equatable, Sendable {
    public static let widthRange = 0.10...0.35
    public static let heightRange = 0.10...1.0

    public let width: Double
    public let height: Double

    public init(width: Double = 0.18, height: Double = 1) {
        self.width = width.isFinite ? min(max(width, Self.widthRange.lowerBound), Self.widthRange.upperBound) : 0.18
        self.height = height.isFinite ? min(max(height, Self.heightRange.lowerBound), Self.heightRange.upperBound) : 1
    }
}

/// Pure geometry helpers. All input points are normalised to 0…1.
public struct EdgeGeometry: Equatable, Sendable {
    public var left: EdgeArea
    public var right: EdgeArea
    public var mediaStripHeight: Double
    public var cornerSize: Double

    public init(left: EdgeArea = EdgeArea(), right: EdgeArea = EdgeArea(),
                mediaStripHeight: Double = 0.18, cornerSize: Double = 0.16) {
        self.left = left
        self.right = right
        self.mediaStripHeight = mediaStripHeight
        self.cornerSize = cornerSize
    }

    /// Side bands can overlap the media strip. The engine resolves direction.
    public func side(at point: CGPoint) -> Edge? {
        guard (0...1).contains(point.x), (0...1).contains(point.y) else { return nil }
        if point.x <= left.width && point.y <= left.height { return .left }
        if point.x >= 1 - right.width && point.y <= right.height { return .right }
        return nil
    }

    /// Quick mute stays available even when the right slide area is shorter.
    public func isQuickMuteCorner(_ point: CGPoint) -> Bool {
        point.x >= 1 - cornerSize && point.y >= 1 - cornerSize
    }

    /// The span of trackpad travel that maps onto a full 0…1 change.
    public func travelSpan(for edge: Edge) -> Double {
        switch edge {
        case .bottom: return 0.75 * max(mediaStripHeight, 0.08)
        case .left: return 0.75 * left.height
        case .right: return 0.75 * right.height
        }
    }
}
