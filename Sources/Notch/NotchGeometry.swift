import CoreGraphics

struct NotchGeometry: Equatable {
    let displayFrame: CGRect
    let cutoutWidth: CGFloat
    let compactSize: CGSize
    let expandedSize: CGSize

    private let shadowClearance: CGFloat = 16

    init(displayFrame: CGRect, safeTop: CGFloat, leftAreaWidth: CGFloat?, rightAreaWidth: CGFloat?) {
        self.displayFrame = displayFrame
        let availableWidth = displayFrame.width
        let hasCutout = safeTop > 0
        if hasCutout {
            // Atoll measures the gap between the two auxiliary menu bar areas.
            let measuredWidth = leftAreaWidth.flatMap { left in
                rightAreaWidth.map { availableWidth - left - $0 }
            }
            cutoutWidth = min(availableWidth, measuredWidth.flatMap { $0 > 0 ? $0 : nil } ?? 185)
        } else {
            cutoutWidth = 0
        }

        let compactWidth = min(availableWidth, hasCutout ? cutoutWidth + 124 : 222)
        compactSize = CGSize(width: compactWidth, height: hasCutout ? safeTop : 29)
        expandedSize = CGSize(
            width: min(availableWidth, max(400, compactWidth + 64)),
            height: compactSize.height + 166
        )
    }

    var windowFrame: CGRect {
        frame(for: CGSize(
            width: min(displayFrame.width, expandedSize.width + shadowClearance * 2),
            height: expandedSize.height + shadowClearance
        ))
    }

    var controlTopPadding: CGFloat { compactSize.height + 8 }

    func surfaceFrame(expanded: Bool) -> CGRect {
        frame(for: expanded ? expandedSize : compactSize)
    }

    func hoverFrame(expanded: Bool) -> CGRect {
        // Keep the uppermost display pixels inside the hover region.
        let margin: CGFloat = expanded ? 7 : 3
        return surfaceFrame(expanded: expanded).insetBy(dx: -margin, dy: -margin)
    }

    private func frame(for size: CGSize) -> CGRect {
        CGRect(x: displayFrame.midX - size.width / 2, y: displayFrame.maxY - size.height,
               width: size.width, height: size.height)
    }
}
