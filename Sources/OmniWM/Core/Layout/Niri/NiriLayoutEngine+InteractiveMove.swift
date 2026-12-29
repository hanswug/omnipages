// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

extension NiriLayoutEngine {
    func hitTestMoveTarget(
        point: CGPoint,
        excludingWindowId: NodeId,
        allowsInsertion: Bool = false,
        in workspaceId: WorkspaceDescriptor.ID
    ) -> MoveHoverTarget? {
        guard let root = root(for: workspaceId) else { return nil }

        for column in root.columns {
            for child in column.children {
                guard let window = child as? NiriWindow,
                      window.id != excludingWindowId,
                      isProjectedFocusableWindow(window, in: workspaceId),
                      let frame = window.renderedFrame ?? window.frame,
                      frame.contains(point)
                else { continue }
                return MoveHoverTarget(
                    nodeId: window.id,
                    token: window.token,
                    direction: allowsInsertion ? WindowMoveGeometry.insertionDirection(at: point, in: frame) : nil
                )
            }
        }

        return nil
    }

    func insertWindowByMove(
        sourceWindowId: NodeId,
        targetWindowId: NodeId,
        position: InsertPosition,
        context: NiriInteractionContext,
        state: inout ViewportState
    ) -> Bool {
        assertSanctionedMutation()
        guard let sourceWindow = findNode(by: sourceWindowId, in: context.workspaceId) as? NiriWindow,
              let targetWindow = findNode(by: targetWindowId, in: context.workspaceId) as? NiriWindow
        else {
            return false
        }

        if let sourceColumn = findColumn(containing: sourceWindow, in: context.workspaceId),
           let targetColumn = findColumn(containing: targetWindow, in: context.workspaceId),
           sourceColumn.id != targetColumn.id,
           !columnCanAcceptTransfer(
               targetColumn,
               adding: sourceWindow,
               in: context.workspaceId,
               geometry: context.sizingGeometry
           )
        {
            return false
        }

        guard stackWindow(
            sourceWindow,
            beside: targetWindow,
            position: position,
            in: context.workspaceId
        ) else {
            return false
        }

        ensureSelectionVisible(
            node: sourceWindow,
            context: context,
            state: &state
        )

        return true
    }

    func stackWindow(
        _ sourceWindow: NiriWindow,
        beside targetWindow: NiriWindow,
        position: InsertPosition,
        removingEmptySource: Bool = true,
        in workspaceId: WorkspaceDescriptor.ID
    ) -> Bool {
        guard let sourceColumn = findColumn(containing: sourceWindow, in: workspaceId),
              let targetColumn = findColumn(containing: targetWindow, in: workspaceId)
        else {
            return false
        }

        guard let targetIdx = targetColumn.children.firstIndex(where: { $0.id == targetWindow.id }) else {
            return false
        }

        let sameColumn = sourceColumn.id == targetColumn.id
        let sourceColumnWillBeEmpty = sourceColumn.children.count == 1 && !sameColumn

        sourceWindow.detach()

        let insertIdx: Int
        if sameColumn {
            let currentTargetIdx = targetColumn.children.firstIndex(where: { $0.id == targetWindow.id }) ?? targetIdx
            insertIdx = position == .before ? currentTargetIdx : currentTargetIdx + 1
        } else {
            insertIdx = position == .before ? targetIdx : targetIdx + 1
        }

        targetColumn.insertChild(sourceWindow, at: insertIdx)

        sourceWindow.size = 1.0
        sourceWindow.height = .default

        finishMoveColumns(
            sourceColumn,
            target: targetColumn,
            removeSource: removingEmptySource && sourceColumnWillBeEmpty
        )

        return true
    }

    private func finishMoveColumns(
        _ sourceColumn: NiriContainer,
        target targetColumn: NiriContainer,
        removeSource: Bool
    ) {
        if removeSource {
            sourceColumn.remove()
        }

        if sourceColumn.isTabbed {
            sourceColumn.clampActiveTileIdx()
        }
        if targetColumn.isTabbed {
            targetColumn.clampActiveTileIdx()
        }
    }
}
