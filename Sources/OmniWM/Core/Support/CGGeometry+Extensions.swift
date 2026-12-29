// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

enum FloatingFrameGeometry {
    static func normalizedOrigin(for frame: CGRect, in visibleFrame: CGRect) -> CGPoint {
        let availableWidth = max(1, visibleFrame.width - frame.width)
        let availableHeight = max(1, visibleFrame.height - frame.height)
        let normalizedX = (frame.origin.x - visibleFrame.minX) / availableWidth
        let normalizedY = (frame.origin.y - visibleFrame.minY) / availableHeight
        return CGPoint(
            x: min(max(0, normalizedX), 1),
            y: min(max(0, normalizedY), 1)
        )
    }

    static func origin(
        from normalizedOrigin: CGPoint,
        windowSize: CGSize,
        in visibleFrame: CGRect
    ) -> CGPoint {
        let availableWidth = max(0, visibleFrame.width - windowSize.width)
        let availableHeight = max(0, visibleFrame.height - windowSize.height)
        return CGPoint(
            x: visibleFrame.minX + min(max(0, normalizedOrigin.x), 1) * availableWidth,
            y: visibleFrame.minY + min(max(0, normalizedOrigin.y), 1) * availableHeight
        )
    }

    static func clamped(_ frame: CGRect, in visibleFrame: CGRect) -> CGRect {
        let maxX = visibleFrame.maxX - frame.width
        let maxY = visibleFrame.maxY - frame.height
        let clampedX = min(max(frame.origin.x, visibleFrame.minX), max(maxX, visibleFrame.minX))
        let clampedY = min(max(frame.origin.y, visibleFrame.minY), max(maxY, visibleFrame.minY))
        return CGRect(origin: CGPoint(x: clampedX, y: clampedY), size: frame.size)
    }
}

enum FrameTolerance {
    static let frameWrite: CGFloat = 1.0
    static let screenMatch: CGFloat = 2.0
    static let managedReplacementCenter: CGFloat = 96
    static let managedReplacementSize: CGFloat = 64
}

extension CGSize {
    func isWithinFrameTolerance(of other: CGSize) -> Bool {
        abs(width - other.width) <= FrameTolerance.frameWrite
            && abs(height - other.height) <= FrameTolerance.frameWrite
    }

    func hasFinitePositiveDimensions() -> Bool {
        width.isFinite && height.isFinite && width > 0 && height > 0
    }
}

extension CGRect {
    var center: CGPoint {
        CGPoint(x: midX, y: midY)
    }

    func approximatelyEqual(to other: CGRect, tolerance: CGFloat = 10) -> Bool {
        abs(origin.x - other.origin.x) < tolerance &&
            abs(origin.y - other.origin.y) < tolerance &&
            abs(width - other.width) < tolerance &&
            abs(height - other.height) < tolerance
    }
}

extension CGPoint {
    func distanceSquared(to point: CGPoint) -> CGFloat {
        let dx = x - point.x
        let dy = y - point.y
        return dx * dx + dy * dy
    }
}
