// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

extension NiriLayoutEngine {
    func columnScreenSpan(
        _ column: NiriContainer,
        context: NiriInteractionContext,
        state: ViewportState
    ) -> ClosedRange<CGFloat>? {
        liveColumnStrip(context: context, state: state)
            .first { $0.column === column }
            .map { $0.minX ... $0.maxX }
    }

    private func animateViewDrift(_ drift: CGFloat, context: NiriInteractionContext, state: inout ViewportState) {
        state.animateToOffset(
            state.viewOffset + drift,
            motion: context.motion,
            config: windowMovementAnimationConfig,
            scale: displayScale(in: context.workspaceId)
        )
    }

    func centreColumn(
        _ column: NiriContainer,
        on centre: CGFloat,
        animated: Bool,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) {
        let horizontal = context.orientation == .horizontal
        let span = horizontal ? column.settledWidth : column.settledHeight
        let cached = horizontal ? column.cachedWidth : column.cachedHeight
        if horizontal { column.cachedWidth = span } else { column.cachedHeight = span }
        let strip = liveColumnStrip(context: context, state: state)
        if horizontal { column.cachedWidth = cached } else { column.cachedHeight = cached }
        guard let after = strip.first(where: { $0.column === column }) else { return }
        let limits = primaryScreenBounds(in: context)
        let lowest = limits.lowerBound
        let highest = max(lowest, limits.upperBound - span)
        var drift = after.minX - min(max(centre - span / 2, lowest), highest)
        if let centred = fittingStripDrift(strip, context: context) {
            drift = centred
        } else if !centresFocusedColumn(in: context.workspaceId),
                  let ends = keptStripEndsDrift(strip: strip, context: context)
        {
            drift = min(max(drift, ends.lowest), ends.highest)
        }
        guard abs(drift) > 0.5 else { return }
        if animated {
            animateViewDrift(drift, context: context, state: &state)
        } else {
            state.jumpOffset(to: state.viewOffset + drift)
        }
    }

    func centresFocusedColumn(in workspaceId: WorkspaceDescriptor.ID) -> Bool {
        let settings = effectiveSettings(in: workspaceId)
        return settings.centerFocusedColumn == .always
            || (settings.alwaysCenterSingleColumn && columns(in: workspaceId).count == 1)
    }
}

extension NiriLayoutEngine {
    func primaryScreenBounds(in context: NiriInteractionContext) -> ClosedRange<CGFloat> {
        let lowest = context.primaryOrigin + context.gaps
        let highest = max(lowest, context.primaryEnd - context.gaps)
        return lowest ... highest
    }

    func viewportEdgeRules(in workspaceId: WorkspaceDescriptor.ID) -> ViewportEdgeRules {
        ViewportEdgeRules(
            keepsStripEndsOnScreen: policies.keepsStripEndsOnScreen,
            centersFittingStrip: centresFittingStrip(in: workspaceId)
        )
    }
}
