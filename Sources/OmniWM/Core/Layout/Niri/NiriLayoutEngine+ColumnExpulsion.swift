// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation
import QuartzCore

extension NiriLayoutEngine {
    func expelWindow(
        _ window: NiriWindow,
        to direction: Direction,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) -> Bool {
        guard direction == .left || direction == .right else { return false }
        return expelWindow(window, into: direction == .right ? .after : .before, context: context, state: &state)
    }

    private enum ExpelSlot {
        case before
        case after
    }

    private func expelWindow(
        _ window: NiriWindow,
        into slot: ExpelSlot,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) -> Bool {
        guard let currentColumn = findColumn(containing: window, in: context.workspaceId),
              let root = root(for: context.workspaceId),
              let currentColIdx = columnIndex(of: currentColumn, in: context.workspaceId)
        else {
            return false
        }

        let snapshot = prepareColumnMutation(context: context)
        let previousProjectedAnchor = projectedViewportAnchor(
            state: state, geometry: snapshot.geometry, in: context.workspaceId
        )
        let now = animationClock?.now() ?? CACurrentMediaTime()
        let cols = columns(in: context.workspaceId)

        let sourceSample = sampleTransferredWindow(
            window, in: (currentColumn, currentColIdx), columns: cols, state: state,
            sampling: ColumnRenderSampling(geometry: snapshot.geometry, time: now, context: context)
        )

        let selectedColumn = state.selectedNodeId.flatMap { findNode(by: $0, in: context.workspaceId) }
            .flatMap { $0 === window ? nil : column(of: $0) }
        let wasTabbed = currentColumn.displayMode == .tabbed
        let newColumn = expelIntoNewColumn(
            window, from: currentColumn, root: root, slot: slot
        )
        state.fullscreenViewportRestore = nil
        if let selectedColumn, let index = columnIndex(of: selectedColumn, in: context.workspaceId) {
            state.activeColumnIndex = index
            state.activatePrevColumnOnRemoval = nil
        }

        animateInsertedColumn(newColumn, snapshot: snapshot, context: context, state: state)

        let currentGeometry = completeColumnMutation(from: snapshot, context: context)
        animateExpelledWindow(
            window, into: newColumn,
            sample: WindowTransferAnimationSample(
                source: sourceSample, geometry: currentGeometry, time: now, context: context
            ), state: state
        )

        if wasTabbed, !currentColumn.children.isEmpty {
            currentColumn.clampActiveTileIdx()
            updateTabbedColumnVisibility(column: currentColumn)
        }

        cleanupEmptyColumn(currentColumn, in: context.workspaceId, state: &state)

        if selectedColumn == nil {
            ensureSelectionVisible(
                node: window,
                context: context,
                state: &state,
                previousProjectedAnchor: previousProjectedAnchor
            )
        }

        return true
    }

    private func expelIntoNewColumn(
        _ window: NiriWindow,
        from currentColumn: NiriContainer,
        root: NiriRoot,
        slot: ExpelSlot
    ) -> NiriContainer {
        currentColumn.adjustActiveTileIdxForRemoval(of: window)

        let newColumn = NiriContainer()
        copyContainerSizingState(from: currentColumn, to: newColumn)

        window.detach()
        switch slot {
        case .before:
            root.insertBefore(newColumn, reference: currentColumn)
        case .after:
            root.insertAfter(newColumn, reference: currentColumn)
        }

        newColumn.appendChild(window)
        resetMovedWindowColumnLocalSizing(window)
        window.isHiddenInTabbedMode = false

        return newColumn
    }
}
