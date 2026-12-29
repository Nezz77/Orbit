import Foundation

/// Sizes belong to physical sides, even when the volume and brightness actions swap.
struct GestureAreas: Equatable {
    private(set) var geometry: EdgeGeometry
    private(set) var linked: Bool

    init(defaults: UserDefaults) {
        let saved = defaults.dictionary(forKey: "trackpad.areas") as? [String: Double]
        let oldWidth = defaults.object(forKey: "trackpad.edgeWidth") as? Double ?? 0.18
        let oldHeight = defaults.bool(forKey: "trackpad.bottomOnly") ? 0.25 : 1.0
        let left = EdgeArea(width: saved?["leftWidth"] ?? oldWidth, height: saved?["leftHeight"] ?? oldHeight)
        linked = (saved?["linked"] ?? 1) != 0
        let right = linked ? left : EdgeArea(width: saved?["rightWidth"] ?? oldWidth,
                                            height: saved?["rightHeight"] ?? oldHeight)
        // The old shared width also set the thickness of the bottom media strip.
        let stripHeight = saved?["mediaStripHeight"] ?? oldWidth
        geometry = EdgeGeometry(left: left, right: right, mediaStripHeight: Self.clampStripHeight(stripHeight))
    }

    func save(to defaults: UserDefaults) {
        defaults.set(["leftWidth": geometry.left.width, "leftHeight": geometry.left.height,
                      "rightWidth": geometry.right.width, "rightHeight": geometry.right.height,
                      "mediaStripHeight": geometry.mediaStripHeight, "linked": linked ? 1.0 : 0.0],
                     forKey: "trackpad.areas")
    }

    mutating func setLinked(_ value: Bool) {
        linked = value
        if linked { geometry.right = geometry.left }
    }

    mutating func setArea(_ area: EdgeArea, for edge: Edge) {
        guard edge != .bottom else { return }
        if linked || edge == .left { geometry.left = area }
        if linked || edge == .right { geometry.right = area }
    }

    mutating func setBothHeights(_ height: Double) {
        geometry.left = EdgeArea(width: geometry.left.width, height: height)
        geometry.right = EdgeArea(width: geometry.right.width, height: height)
    }

    // Editing an individual side should never resize the bottom media strip.
    var mediaStripHeight: Double {
        get { geometry.mediaStripHeight }
        set { geometry.mediaStripHeight = Self.clampStripHeight(newValue) }
    }

    static let mediaHeightRange = 0.10...0.30

    private static func clampStripHeight(_ value: Double) -> Double {
        guard value.isFinite else { return 0.18 }
        return min(max(value, mediaHeightRange.lowerBound), mediaHeightRange.upperBound)
    }
}
