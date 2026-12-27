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

/// Pure geometry helpers. All input points are normalised to 0…1.
public struct EdgeGeometry: Sendable {
    /// Width of the edge band as a fraction of the trackpad dimension.
    public var edgeWidth: Double
    /// Restrict the left/right edges to the lower quarter of the trackpad.
    public var bottomQuarterOnly: Bool
    /// Size of the top-right corner used for Quick Mute.
    public var cornerSize: Double

    public init(edgeWidth: Double = 0.18, bottomQuarterOnly: Bool = false, cornerSize: Double = 0.16) {
        self.edgeWidth = min(max(edgeWidth, 0.05), 0.45)
        self.bottomQuarterOnly = bottomQuarterOnly
        self.cornerSize = cornerSize
    }

    /// Side bands can overlap the media strip. The engine resolves direction.
    public func side(at point: CGPoint) -> Edge? {
        guard (0...1).contains(point.x), (0...1).contains(point.y),
              !bottomQuarterOnly || point.y <= 0.25 else { return nil }
        if point.x <= edgeWidth { return .left }
        if point.x >= 1 - edgeWidth { return .right }
        return nil
    }

    /// The top-right corner region used for Quick Mute.
    public func isQuickMuteCorner(_ point: CGPoint) -> Bool {
        let x = Double(point.x)
        let y = Double(point.y)
        return x >= 1 - cornerSize && y >= 1 - cornerSize
    }

    /// The span of trackpad travel that maps onto a full 0…1 change.
    public func travelSpan(for edge: Edge) -> Double {
        switch edge {
        case .bottom:
            return 0.75 * max(edgeWidth, 0.08)
        case .left, .right:
            let usable = bottomQuarterOnly ? 0.25 : 1.0
            return 0.75 * usable
        }
    }
}
