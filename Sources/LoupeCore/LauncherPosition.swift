import CoreGraphics
import Foundation

public struct LauncherPosition: Equatable, Codable, Sendable {
    public static let defaultPosition = Self(centerXRatio: 0.5, topYRatio: 0.20)

    public let centerXRatio: CGFloat
    public let topYRatio: CGFloat

    public init(centerXRatio: CGFloat, topYRatio: CGFloat) {
        self.centerXRatio = centerXRatio.isFinite ? min(max(centerXRatio, 0), 1) : 0.5
        self.topYRatio = topYRatio.isFinite ? min(max(topYRatio, 0), 1) : 0.20
    }

    public init(topCenter: CGPoint, in visibleFrame: CGRect) {
        let frame = Self.safeFrame(visibleFrame)
        self.init(
            centerXRatio: frame.width > 0 ? (topCenter.x - frame.minX) / frame.width : 0.5,
            topYRatio: frame.height > 0 ? (frame.maxY - topCenter.y) / frame.height : 0.20
        )
    }

    public func topCenter(in visibleFrame: CGRect) -> CGPoint {
        let frame = Self.safeFrame(visibleFrame)
        return CGPoint(
            x: frame.minX + frame.width * centerXRatio,
            y: frame.maxY - frame.height * topYRatio
        )
    }

    public struct Placement: Equatable, Sendable {
        public let topCenter: CGPoint
        public let snappedHorizontally: Bool
        public let snappedVertically: Bool

        public init(topCenter: CGPoint, snappedHorizontally: Bool, snappedVertically: Bool) {
            self.topCenter = topCenter
            self.snappedHorizontally = snappedHorizontally
            self.snappedVertically = snappedVertically
        }
    }

    public static func place(
        _ proposed: CGPoint, in visibleFrame: CGRect, barWidth: CGFloat, minimumHeight: CGFloat,
        snap: Bool = false
    ) -> Placement {
        let frame = Self.safeFrame(visibleFrame)
        let safeWidth = barWidth.isFinite ? max(0, barWidth) : 0
        let safeMinHeight = minimumHeight.isFinite ? max(0, minimumHeight) : 0
        let defaultTopCenter = defaultPosition.topCenter(in: frame)
        let safeProposedX = proposed.x.isFinite ? proposed.x : defaultTopCenter.x
        let safeProposedY = proposed.y.isFinite ? proposed.y : defaultTopCenter.y

        let halfWidth = min(safeWidth, frame.width) / 2
        let minimumTop = frame.minY + min(safeMinHeight, frame.height)
        let horizontal = snap && abs(safeProposedX - defaultTopCenter.x) <= 10
        let vertical = snap && defaultTopCenter.y >= minimumTop && abs(safeProposedY - defaultTopCenter.y) <= 10

        let rawX = horizontal ? defaultTopCenter.x : safeProposedX
        let rawY = vertical ? defaultTopCenter.y : safeProposedY
        let clampedX = min(max(rawX, frame.minX + halfWidth), frame.maxX - halfWidth)
        let clampedY = min(max(rawY, minimumTop), frame.maxY)

        return Placement(
            topCenter: CGPoint(x: clampedX, y: clampedY),
            snappedHorizontally: horizontal,
            snappedVertically: vertical
        )
    }

    private static func safeFrame(_ rect: CGRect) -> CGRect {
        guard !rect.isNull, !rect.isInfinite else { return .zero }
        let standardized = rect.standardized
        guard standardized.minX.isFinite, standardized.minY.isFinite,
              standardized.maxX.isFinite, standardized.maxY.isFinite,
              standardized.width.isFinite, standardized.height.isFinite else {
            return .zero
        }
        return standardized
    }
}
