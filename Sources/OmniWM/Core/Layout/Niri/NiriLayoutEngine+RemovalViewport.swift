// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation
import QuartzCore

extension NiriLayoutEngine {
    func correctViewportAfterColumnRemoval(
        context: NiriInteractionContext,
        state: inout ViewportState,
        preservesCenteredView: Bool = false
    ) -> Bool {
        let cols = columns(in: context.workspaceId)
        guard !cols.isEmpty else { return false }

        let monitor = monitorForWorkspace(context.workspaceId)
        resolvePrimaryContainerSpans(
            in: context.workspaceId,
            workingFrame: context.workingFrame, gaps: context.gaps,
            orientation: context.orientation, motion: context.motion
        )
        let sizeKeyPath = context.orientation.settledSpanKeyPath
        let activeIdx = state.activeColumnIndex.clamped(to: 0 ... (cols.count - 1))
        state.activeColumnIndex = activeIdx
        let activePosition = state.containerPosition(
            at: activeIdx, containers: cols, gap: context.gaps, sizeKeyPath: sizeKeyPath
        )
        let viewStart = activePosition + state.viewOffset
        let settle = NiriViewportSettle(
            activePosition: activePosition, viewStart: viewStart, viewportSpan: context.primarySpan, gap: context.gaps,
            keepsStripEndsOnScreen: policies.keepsStripEndsOnScreen, preservesCenteredView: preservesCenteredView
        )
        let scale = displayScale(in: context.workspaceId)
        let offset = settle.correction(
            stripSpan: { state.totalSpan(containers: cols, gap: context.gaps, sizeKeyPath: sizeKeyPath) },
            centeredOffset: {
                let target = ViewportColumnTarget(
                    index: activeIdx, position: activePosition, span: cols[activeIdx][keyPath: sizeKeyPath],
                    mode: cols[activeIdx].effectiveSizingMode, columnCount: cols.count
                )
                return ViewportFittingAreas(geometry: NiriViewportGeometry(
                    gap: context.gaps, viewportSpan: context.primarySpan, orientation: context.orientation,
                    workingArea: context.workingFrame, viewFrame: monitor?.frame, scale: scale
                )).alignedOffset(.center, currentViewStart: viewStart, target: target, gap: context.gaps)
            },
            fitOffset: { proposedStart in
                state.computeVisibleOffset(
                    containerIndex: activeIdx, containers: cols, context: context, currentViewStart: proposedStart,
                    edges: .init(), scale: scale, viewFrame: monitor?.frame
                )
            }
        )
        guard let offset else { return false }
        state.animateToOffset(offset, motion: context.motion, scale: scale)
        return true
    }
}
