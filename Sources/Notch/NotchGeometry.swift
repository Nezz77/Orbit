import CoreGraphics

struct NotchGeometry: Equatable {
    let displayFrame: CGRect
    let cutoutWidth: CGFloat
    let centerX: CGFloat
    let hasCutout: Bool
    let compactSize: CGSize
    let expandedSize: CGSize

    private let shadowClearance: CGFloat = 16

    init(
        displayFrame: CGRect,
        safeTop: CGFloat,
        leftAreaWidth: CGFloat?,
        rightAreaWidth: CGFloat?,
        expandedWidth: CGFloat = 640,
        expandedHeight: CGFloat = 200,
        minimalistic: Bool = false
    ) {
        self.displayFrame = displayFrame
        let availableWidth = displayFrame.width
        let hasCutout = safeTop > 0
        self.hasCutout = hasCutout
        if hasCutout, let left = leftAreaWidth, let right = rightAreaWidth,
           left > 0, right > 0, left + right < availableWidth {
            // Use the gap between the two menu bar regions, in global screen coordinates.
            cutoutWidth = availableWidth - left - right
            centerX = displayFrame.minX + left + cutoutWidth / 2
        } else {
            cutoutWidth = hasCutout ? min(availableWidth, 185) : 0
            centerX = displayFrame.midX
        }

        let compactWidth = min(availableWidth, hasCutout ? cutoutWidth + 124 : 222)
        compactSize = CGSize(width: compactWidth, height: hasCutout ? safeTop : 32)
        let targetWidth = minimalistic ? min(440, expandedWidth) : expandedWidth
        let targetHeight = minimalistic ? min(130, expandedHeight) : expandedHeight
        expandedSize = CGSize(
            width: min(availableWidth - 20, max(400, targetWidth)),
            height: compactSize.height + targetHeight
        )
    }

    var windowFrame: CGRect {
        frame(for: CGSize(
            width: min(displayFrame.width, expandedSize.width + shadowClearance * 2),
            height: expandedSize.height + shadowClearance
        ))
    }

    var controlTopPadding: CGFloat { compactSize.height + 8 }

    func promptFrame(size: CGSize, visibleFrame: CGRect) -> CGRect {
        // A hidden menu bar changes visibleFrame, but the camera stays in place.
        let top = displayFrame.maxY
        let width = min(size.width, max(1, visibleFrame.width - 20))
        let height = min(size.height, max(1, top - visibleFrame.minY - 20))
        let x = min(max(centerX - width / 2, visibleFrame.minX), visibleFrame.maxX - width)
        return CGRect(x: x, y: top - height, width: width, height: height)
    }

    func surfaceFrame(expanded: Bool) -> CGRect {
        frame(for: expanded ? expandedSize : compactSize)
    }

    func hoverFrame(expanded: Bool) -> CGRect {
        // Keep the uppermost display pixels inside the hover region.
        let margin: CGFloat = expanded ? 7 : 3
        return surfaceFrame(expanded: expanded).insetBy(dx: -margin, dy: -margin)
    }

    private func frame(for size: CGSize) -> CGRect {
        CGRect(x: centerX - size.width / 2, y: displayFrame.maxY - size.height,
               width: size.width, height: size.height)
    }
}
