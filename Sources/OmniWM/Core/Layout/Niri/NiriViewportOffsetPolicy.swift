// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

struct NiriViewportVisibility {
    let index: Int
    let count: Int
    let position: CGFloat
    let viewStart: CGFloat
    let edges: ViewportEdgeRules
}

extension NiriViewportGeometry {
    @inline(__always)
    func visibleOffset(
        _ request: NiriViewportVisibility,
        mode: @autoclosure () -> SizingMode,
        spanAt: (Int) -> CGFloat
    ) -> CGFloat {
        let target = ViewportColumnTarget(
            index: request.index, position: request.position, span: spanAt(request.index), mode: mode(),
            columnCount: request.count
        )
        let areas = ViewportFittingAreas(geometry: self)
        var offset = areas.fitOffset(currentViewStart: request.viewStart, target: target, gap: gap)
        guard target.mode == .normal else { return offset }
        if request.edges.keepsStripEndsOnScreen,
           let range = ViewportState.stripEndOffsets(
               stripSpan: stripSpan(count: request.count, spanAt: spanAt),
               viewSpan: viewportSpan,
               gap: gap
           )
        {
            offset = (request.position + offset).clamped(to: range) - request.position
        }
        return offset
    }

    @inline(__always)
    func stripSpan(count: Int, spanAt: (Int) -> CGFloat) -> CGFloat {
        var span: CGFloat = 0
        for index in 0 ..< count {
            span += spanAt(index)
        }
        return span + CGFloat(max(count - 1, 0)) * gap
    }
}

struct NiriViewportSettle {
    let activePosition: CGFloat
    let viewStart: CGFloat
    let viewportSpan: CGFloat
    let gap: CGFloat
    let keepsStripEndsOnScreen: Bool
    let preservesCenteredView: Bool

    @inline(__always)
    func correction(
        stripSpan: () -> CGFloat,
        centeredOffset: () -> CGFloat,
        fitOffset: (_ proposedStart: CGFloat) -> CGFloat
    ) -> CGFloat? {
        let contentEdge = stripSpan() - viewportSpan + gap
        let clampedStart = viewStart.clamped(to: min(-gap, contentEdge) ... max(-gap, contentEdge))
        guard abs(clampedStart - viewStart) > 0.5 else { return nil }
        if !keepsStripEndsOnScreen, preservesCenteredView,
           abs(activePosition + centeredOffset() - viewStart) <= 0.5
        {
            return nil
        }
        return changedOffset(fitOffset(clampedStart))
    }

    private func changedOffset(_ offset: CGFloat) -> CGFloat? {
        abs(activePosition + offset - viewStart) > 0.5 ? offset : nil
    }
}

extension ViewportState {
    static func visibilityCorrection(from offset: CGFloat, to target: CGFloat, scale: CGFloat) -> CGFloat? {
        abs(target - offset) <= 1 / max(scale, 1) ? nil : target
    }
}
