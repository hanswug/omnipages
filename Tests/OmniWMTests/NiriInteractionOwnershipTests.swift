// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

class NiriInteractionTestCase: XCTestCase {
    let workingFrame = CGRect(x: 0, y: 0, width: 1600, height: 900)

    func addWindow(
        _ engine: NiriLayoutEngine,
        pid: pid_t,
        windowId: Int = 1,
        to workspaceId: WorkspaceDescriptor.ID,
        after node: NiriNode? = nil
    ) -> NiriWindow {
        engine.addWindow(
            token: WindowToken(pid: pid, windowId: windowId),
            to: workspaceId,
            afterSelection: node?.id
        )
    }

    func beginResize(
        _ engine: NiriLayoutEngine,
        window: NiriWindow,
        in workspaceId: WorkspaceDescriptor.ID
    ) -> Bool {
        let frame = layout(engine, in: workspaceId)[window.token] ?? .zero
        return engine.interactiveResizeBegin(
            windowId: window.id,
            edges: .right,
            startLocation: CGPoint(x: frame.maxX, y: frame.midY),
            in: workspaceId,
            orientation: .horizontal
        )
    }

    func layout(
        _ engine: NiriLayoutEngine,
        in workspaceId: WorkspaceDescriptor.ID,
        state: ViewportState = ViewportState()
    ) -> [WindowToken: CGRect] {
        engine.calculateLayout(
            state: state,
            workspaceId: workspaceId,
            monitorFrame: workingFrame,
            gaps: (horizontal: 0, vertical: 0),
            orientation: .horizontal
        )
    }

    func removeWindows(
        _ tokens: Set<WindowToken>,
        from engine: NiriLayoutEngine,
        in workspaceId: WorkspaceDescriptor.ID
    ) -> NiriLayoutEngine.NiriRemovalResult {
        var state = ViewportState()
        return engine.removeWindows(
            tokens,
            context: .init(
                workspaceId: workspaceId,
                motion: .disabled,
                workingFrame: workingFrame,
                gaps: 0,
                orientation: .horizontal
            ),
            state: &state,
            selectedNodeId: nil,
            removedNodeIds: []
        )
    }

    func windowOrder(
        _ engine: NiriLayoutEngine,
        in workspaceId: WorkspaceDescriptor.ID
    ) -> [WindowToken] {
        engine.columns(in: workspaceId).flatMap { $0.windowNodes.map(\.token) }
    }
}

final class NiriInteractionOwnershipTests: NiriInteractionTestCase {
    func testInteractiveResizeUpdateAndEndRemainOwnedByStartingWorkspace() throws {
        let engine = NiriLayoutEngine()
        let workspaceA = WorkspaceDescriptor.ID()
        let workspaceB = WorkspaceDescriptor.ID()
        let source = addWindow(engine, pid: 1_003, to: workspaceA)
        _ = addWindow(engine, pid: 1_004, to: workspaceB)
        var stateA = ViewportState()
        let framesA = layout(engine, in: workspaceA, state: stateA)
        _ = layout(engine, in: workspaceB)
        let sourceFrame = try XCTUnwrap(framesA[source.token])
        let sourceWidthBefore = try XCTUnwrap(engine.columns(in: workspaceA).first?.cachedWidth)
        let foreignWidthBefore = try XCTUnwrap(engine.columns(in: workspaceB).first?.cachedWidth)

        XCTAssertTrue(
            engine.interactiveResizeBegin(
                windowId: source.id,
                edges: .right,
                startLocation: CGPoint(x: sourceFrame.maxX, y: sourceFrame.midY),
                in: workspaceA,
                orientation: .horizontal
            )
        )
        XCTAssertTrue(
            engine.interactiveResizeUpdate(
                currentLocation: CGPoint(x: sourceFrame.maxX + 100, y: sourceFrame.midY),
                monitorFrame: workingFrame,
                gaps: LayoutGaps(horizontal: 0, vertical: 0)
            )
        )
        engine.interactiveResizeEnd(
            motion: .disabled,
            state: &stateA,
            workingFrame: workingFrame,
            gaps: 0
        )
        XCTAssertGreaterThan(
            try XCTUnwrap(engine.columns(in: workspaceA).first?.cachedWidth),
            sourceWidthBefore
        )
        XCTAssertEqual(
            try XCTUnwrap(engine.columns(in: workspaceB).first?.cachedWidth),
            foreignWidthBefore
        )
        XCTAssertNil(engine.interactiveResize)
    }

    func testHorizontalInteractiveResizeUsesRenderedSingleWindowWidthWhenCacheIsEmpty() throws {
        let engine = NiriLayoutEngine()
        let workspaceId = WorkspaceDescriptor.ID()
        let window = addWindow(engine, pid: 1_024, to: workspaceId)
        let frame = try XCTUnwrap(layout(engine, in: workspaceId)[window.token])
        let column = try XCTUnwrap(engine.findColumn(containing: window, in: workspaceId))
        XCTAssertEqual(column.cachedWidth, 0)

        XCTAssertTrue(
            engine.interactiveResizeBegin(
                windowId: window.id,
                edges: .right,
                startLocation: CGPoint(x: frame.maxX, y: frame.midY),
                in: workspaceId,
                orientation: .horizontal
            )
        )
        XCTAssertTrue(
            engine.interactiveResizeUpdate(
                currentLocation: CGPoint(x: frame.maxX - 120, y: frame.midY),
                monitorFrame: workingFrame,
                gaps: LayoutGaps(horizontal: 0, vertical: 0)
            )
        )

        let expectedWidth = frame.width - 120
        XCTAssertEqual(column.cachedWidth, expectedWidth)
        XCTAssertEqual(column.width, .fixed(expectedWidth))
        XCTAssertTrue(column.hasManualSingleWindowWidthOverride)
    }

    func testHorizontalInteractiveResizeCanonicalizesWidthStateAndTransfersIt() throws {
        let engine = NiriLayoutEngine()
        let sourceWorkspace = WorkspaceDescriptor.ID()
        let targetWorkspace = WorkspaceDescriptor.ID()
        let source = addWindow(engine, pid: 1_025, to: sourceWorkspace)
        let sibling = addWindow(engine, pid: 1_025, windowId: 2, to: sourceWorkspace, after: source)
        let sourceColumn = try XCTUnwrap(engine.findColumn(containing: source, in: sourceWorkspace))
        var state = ViewportState()
        XCTAssertTrue(
            engine.consumeWindow(
                sibling,
                into: sourceColumn,
                enteringFrom: .down,
                context: .init(
                    workspaceId: sourceWorkspace,
                    motion: .disabled,
                    workingFrame: workingFrame,
                    gaps: 0,
                    orientation: .horizontal
                ),
                state: &state
            )
        )
        let sourceFrame = try XCTUnwrap(layout(engine, in: sourceWorkspace)[source.token])
        sourceColumn.presetWidthIdx = 2
        sourceColumn.isFullWidth = true
        sourceColumn.savedWidth = .proportion(0.4)
        sourceColumn.hasManualSingleWindowWidthOverride = false
        engine.resolvePrimaryContainerSpans(
            in: sourceWorkspace, workingFrame: workingFrame, gaps: 0, orientation: .horizontal
        )
        let sourceAnimation = SpringAnimation(
            from: Double(sourceColumn.cachedWidth),
            to: Double(sourceColumn.cachedWidth + 100),
            startTime: 0,
            config: .niriWindowMovement,
            displayRefreshRate: 60
        )
        sourceColumn.widthAnimation = sourceAnimation
        sourceColumn.targetWidth = sourceColumn.cachedWidth + 100

        XCTAssertTrue(
            engine.interactiveResizeBegin(
                windowId: source.id,
                edges: .right,
                startLocation: CGPoint(x: sourceFrame.maxX, y: sourceFrame.midY),
                in: sourceWorkspace,
                orientation: .horizontal
            )
        )
        XCTAssertTrue(sourceColumn.widthAnimation === sourceAnimation)
        XCTAssertEqual(sourceColumn.targetWidth, sourceColumn.cachedWidth + 100)
        XCTAssertTrue(
            engine.interactiveResizeUpdate(
                currentLocation: CGPoint(x: sourceFrame.maxX - 120, y: sourceFrame.midY),
                monitorFrame: workingFrame,
                gaps: LayoutGaps(horizontal: 0, vertical: 0)
            )
        )

        let resizedWidth = sourceColumn.cachedWidth
        XCTAssertEqual(resizedWidth, sourceFrame.width - 120)
        XCTAssertEqual(sourceColumn.width, .fixed(resizedWidth))
        XCTAssertNil(sourceColumn.presetWidthIdx)
        XCTAssertFalse(sourceColumn.isFullWidth)
        XCTAssertNil(sourceColumn.savedWidth)
        XCTAssertTrue(sourceColumn.hasManualSingleWindowWidthOverride)
        XCTAssertNil(sourceColumn.widthAnimation)
        XCTAssertNil(sourceColumn.targetWidth)

        engine.interactiveResizeEnd(
            motion: .disabled,
            state: &state,
            workingFrame: workingFrame,
            gaps: 0
        )
        var targetState = ViewportState()
        XCTAssertNotNil(
            engine.moveWindowToWorkspace(
                source,
                from: sourceWorkspace,
                to: targetWorkspace,
                sourceState: &state,
                targetState: &targetState
            )
        )

        let targetColumn = try XCTUnwrap(engine.findColumn(containing: source, in: targetWorkspace))
        XCTAssertEqual(targetColumn.width, .fixed(resizedWidth))
        XCTAssertNil(targetColumn.presetWidthIdx)
        XCTAssertFalse(targetColumn.isFullWidth)
        XCTAssertNil(targetColumn.savedWidth)
        XCTAssertTrue(targetColumn.hasManualSingleWindowWidthOverride)
        XCTAssertEqual(targetColumn.cachedWidth, 0)
        XCTAssertNil(targetColumn.widthAnimation)
        XCTAssertNil(targetColumn.targetWidth)
        let targetFrame = try XCTUnwrap(layout(engine, in: targetWorkspace)[source.token])
        XCTAssertEqual(targetFrame.width, resizedWidth)
        XCTAssertTrue(engine.findColumn(containing: sibling, in: sourceWorkspace) === sourceColumn)
        XCTAssertEqual(sourceColumn.width, .fixed(resizedWidth))
        XCTAssertEqual(sourceColumn.cachedWidth, resizedWidth)
        XCTAssertFalse(sourceColumn.hasManualSingleWindowWidthOverride)
        XCTAssertEqual(layout(engine, in: sourceWorkspace)[sibling.token], workingFrame)
    }
}

final class NiriInteractionLifecycleTests: NiriInteractionTestCase {
    func testWorkspaceRemovalClearsInteractionAndPermitsAnotherWorkspace() {
        let engine = NiriLayoutEngine()
        let workspaceA = WorkspaceDescriptor.ID()
        let workspaceB = WorkspaceDescriptor.ID()
        let source = addWindow(engine, pid: 1_007, to: workspaceA)
        let next = addWindow(engine, pid: 1_008, to: workspaceB)
        XCTAssertTrue(beginResize(engine, window: source, in: workspaceA))
        XCTAssertFalse(beginResize(engine, window: next, in: workspaceB))

        engine.removeWorkspaceState(workspaceA)

        XCTAssertTrue(engine.interactiveResize == nil)
        XCTAssertTrue(beginResize(engine, window: next, in: workspaceB))
    }

    func testSimpleRemovalClearsOnlyMatchingResizeSessions() {
        let resizeEngine = NiriLayoutEngine()
        let resizeWorkspaceA = WorkspaceDescriptor.ID()
        let resizeWorkspaceB = WorkspaceDescriptor.ID()
        let resizeSource = addWindow(resizeEngine, pid: 1_011, to: resizeWorkspaceA)
        let unrelatedResizeWindow = addWindow(resizeEngine, pid: 1_012, to: resizeWorkspaceB)
        XCTAssertTrue(beginResize(resizeEngine, window: resizeSource, in: resizeWorkspaceA))
        resizeEngine.removeWindow(token: unrelatedResizeWindow.token, in: resizeWorkspaceB)
        XCTAssertNotNil(resizeEngine.interactiveResize)
        resizeEngine.removeWindow(token: resizeSource.token, in: resizeWorkspaceA)
        XCTAssertNil(resizeEngine.interactiveResize)
    }

    func testBatchRemovalClearsMatchingResizeSessions() {
        let resizeEngine = NiriLayoutEngine()
        let resizeWorkspace = WorkspaceDescriptor.ID()
        let resizeSource = addWindow(resizeEngine, pid: 1_014, to: resizeWorkspace)
        _ = addWindow(resizeEngine, pid: 1_014, windowId: 2, to: resizeWorkspace, after: resizeSource)
        XCTAssertTrue(beginResize(resizeEngine, window: resizeSource, in: resizeWorkspace))
        _ = removeWindows([resizeSource.token], from: resizeEngine, in: resizeWorkspace)
        XCTAssertNil(resizeEngine.interactiveResize)
    }

    func testWindowTransferClearsMatchingInteraction() {
        let engine = NiriLayoutEngine()
        let workspaceA = WorkspaceDescriptor.ID()
        let workspaceB = WorkspaceDescriptor.ID()
        let source = addWindow(engine, pid: 1_016, to: workspaceA)
        _ = addWindow(engine, pid: 1_016, windowId: 2, to: workspaceA, after: source)
        XCTAssertTrue(beginResize(engine, window: source, in: workspaceA))
        var sourceState = ViewportState()
        var targetState = ViewportState()

        XCTAssertNotNil(
            engine.moveWindowToWorkspace(
                source,
                from: workspaceA,
                to: workspaceB,
                sourceState: &sourceState,
                targetState: &targetState
            )
        )
        XCTAssertTrue(engine.interactiveResize == nil)
        XCTAssertTrue(beginResize(engine, window: source, in: workspaceB))
    }

    func testColumnTransferClearsMatchingInteraction() throws {
        let engine = NiriLayoutEngine()
        let workspaceA = WorkspaceDescriptor.ID()
        let workspaceB = WorkspaceDescriptor.ID()
        let source = addWindow(engine, pid: 1_018, to: workspaceA)
        let column = try XCTUnwrap(engine.columns(in: workspaceA).first)
        XCTAssertTrue(beginResize(engine, window: source, in: workspaceA))
        var sourceState = ViewportState()
        var targetState = ViewportState()

        XCTAssertNotNil(
            engine.moveColumnToWorkspace(
                column,
                from: workspaceA,
                to: NiriWorkspaceDestination(workspaceId: workspaceB, orientation: .horizontal),
                sourceState: &sourceState,
                targetState: &targetState
            )
        )
        XCTAssertTrue(engine.interactiveResize == nil)
        XCTAssertTrue(beginResize(engine, window: source, in: workspaceB))
    }

    func testSuccessfulRestoreCancelsResizeButNoOpRestorePreservesIt() {
        let firstToken = WindowToken(pid: 1_020, windowId: 1)
        let secondToken = WindowToken(pid: 1_020, windowId: 2)
        let donor = NiriLayoutEngine()
        let donorWorkspace = WorkspaceDescriptor.ID()
        let donorFirst = donor.addWindow(token: firstToken, to: donorWorkspace, afterSelection: nil)
        _ = donor.addWindow(token: secondToken, to: donorWorkspace, afterSelection: donorFirst.id)
        let placements = donor.persistedPlacements(in: donorWorkspace)

        let resizeEngine = NiriLayoutEngine()
        let resizeWorkspace = WorkspaceDescriptor.ID()
        let resizeWindow = resizeEngine.addWindow(token: firstToken, to: resizeWorkspace, afterSelection: nil)
        XCTAssertTrue(beginResize(resizeEngine, window: resizeWindow, in: resizeWorkspace))
        XCTAssertFalse(resizeEngine.restoreInitialPlacements(placements, matching: [firstToken], in: resizeWorkspace))
        XCTAssertNotNil(resizeEngine.interactiveResize)
        XCTAssertTrue(
            resizeEngine.restoreInitialPlacements(
                placements,
                matching: [firstToken, secondToken],
                in: resizeWorkspace
            )
        )
        XCTAssertNil(resizeEngine.interactiveResize)
    }
}

final class NiriInteractionOrientationTests: NiriInteractionTestCase {
    func testHorizontalLeftResizeRebasesViewportByWidthDelta() throws {
        let engine = NiriLayoutEngine()
        let workspaceId = WorkspaceDescriptor.ID()
        let window = addWindow(engine, pid: 1_031, to: workspaceId)
        let frame = try XCTUnwrap(layout(engine, in: workspaceId)[window.token])
        let column = try XCTUnwrap(engine.findColumn(containing: window, in: workspaceId))
        var state = ViewportState()
        state.jumpOffset(to: 75)

        XCTAssertTrue(
            engine.interactiveResizeBegin(
                windowId: window.id,
                edges: .left,
                startLocation: CGPoint(x: frame.minX, y: frame.midY),
                in: workspaceId,
                orientation: .horizontal,
                viewOffset: state.viewOffset
            )
        )
        XCTAssertTrue(
            engine.interactiveResizeUpdate(
                currentLocation: CGPoint(x: frame.minX + 100, y: frame.midY),
                monitorFrame: workingFrame,
                gaps: LayoutGaps(horizontal: 0, vertical: 0),
                viewportState: { mutate in mutate(&state) }
            )
        )

        XCTAssertEqual(column.cachedWidth, frame.width - 100)
        XCTAssertEqual(state.viewOffset, -25)
    }

    func testMoveTargetsOnlyTheVisibleTabOfATabbedColumn() throws {
        let engine = NiriLayoutEngine()
        let workspaceId = WorkspaceDescriptor.ID()
        let source = addWindow(engine, pid: 1_036, to: workspaceId)
        let hidden = addWindow(engine, pid: 1_036, windowId: 2, to: workspaceId, after: source)
        let visible = addWindow(engine, pid: 1_036, windowId: 3, to: workspaceId, after: hidden)
        let column = try XCTUnwrap(engine.findColumn(containing: hidden, in: workspaceId))
        let visibleColumn = try XCTUnwrap(engine.findColumn(containing: visible, in: workspaceId))
        visible.detach()
        visibleColumn.remove()
        column.appendChild(visible)
        column.displayMode = .tabbed
        column.setActiveTileIdx(1)
        engine.updateTabbedColumnVisibility(column: column)
        let frames = layout(engine, in: workspaceId)
        let point = try XCTUnwrap(frames[visible.token]).center
        XCTAssertTrue(try XCTUnwrap(hidden.renderedFrame ?? hidden.frame).contains(point))

        XCTAssertEqual(
            engine.hitTestMoveTarget(point: point, excludingWindowId: source.id, in: workspaceId)?.token, visible.token
        )
    }

    private func portraitLayout(
        _ engine: NiriLayoutEngine,
        in workspaceId: WorkspaceDescriptor.ID,
        state: ViewportState
    ) -> [WindowToken: CGRect] {
        engine.calculateLayout(
            state: state,
            workspaceId: workspaceId,
            monitorFrame: workingFrame,
            gaps: (horizontal: 0, vertical: 0),
            orientation: .vertical
        )
    }

    func testPortraitLeftResizeChangesRenderedWindowWidthWithoutRebasingViewport() throws {
        let engine = NiriLayoutEngine()
        let workspaceId = WorkspaceDescriptor.ID()
        let window = addWindow(engine, pid: 1_032, to: workspaceId)
        let frames = engine.calculateLayout(
            state: ViewportState(),
            workspaceId: workspaceId,
            monitorFrame: workingFrame,
            gaps: (horizontal: 0, vertical: 0),
            orientation: .vertical
        )
        let frame = try XCTUnwrap(frames[window.token])
        let column = try XCTUnwrap(engine.findColumn(containing: window, in: workspaceId))
        var state = ViewportState()
        state.jumpOffset(to: -140)

        XCTAssertTrue(
            engine.interactiveResizeBegin(
                windowId: window.id,
                edges: .left,
                startLocation: CGPoint(x: frame.minX, y: frame.midY),
                in: workspaceId,
                orientation: .vertical,
                viewOffset: state.viewOffset
            )
        )
        XCTAssertTrue(
            engine.interactiveResizeUpdate(
                currentLocation: CGPoint(x: frame.minX + 100, y: frame.midY),
                monitorFrame: workingFrame,
                gaps: LayoutGaps(horizontal: 0, vertical: 0),
                viewportState: { mutate in mutate(&state) }
            )
        )

        XCTAssertEqual(window.windowWidth, .fixed(frame.width - 100))
        XCTAssertEqual(column.cachedWidth, 0)
        XCTAssertFalse(column.hasManualSingleWindowWidthOverride)
        XCTAssertEqual(state.viewOffset, -140)
        let resizedFrames = engine.calculateLayout(
            state: state,
            workspaceId: workspaceId,
            monitorFrame: workingFrame,
            gaps: (horizontal: 0, vertical: 0),
            orientation: .vertical
        )
        XCTAssertEqual(
            try XCTUnwrap(resizedFrames[window.token]).width,
            frame.width - 100
        )
    }

    func testPortraitExpandToAvailablePrimarySpanPreservesViewOrigin() throws {
        let engine = NiriLayoutEngine()
        let workspaceId = WorkspaceDescriptor.ID()
        let first = addWindow(engine, pid: 1_033, to: workspaceId)
        let second = addWindow(engine, pid: 1_033, windowId: 2, to: workspaceId, after: first)
        let portraitFrame = CGRect(x: 0, y: 0, width: 900, height: 1600)
        var state = ViewportState()
        _ = engine.calculateLayout(
            state: state,
            workspaceId: workspaceId,
            monitorFrame: portraitFrame,
            gaps: (horizontal: 0, vertical: 0),
            orientation: .vertical
        )
        let columns = engine.columns(in: workspaceId)
        let targetColumn = try XCTUnwrap(columns.last)
        XCTAssertEqual(targetColumn.cachedHeight, 800)
        XCTAssertFalse(targetColumn.isFullHeight)
        for column in columns {
            column.cachedWidth = 300
        }
        state.activeColumnIndex = 1
        state.selectedNodeId = second.id
        state.jumpOffset(to: -100)
        let viewOriginBefore = state.containerPosition(
            at: state.activeColumnIndex,
            containers: columns,
            gap: 0,
            sizeKeyPath: \.cachedHeight
        ) + state.viewOffset

        engine.expandContainerToAvailablePrimarySpan(
            targetColumn,
            context: .init(
                workspaceId: workspaceId,
                motion: .disabled,
                workingFrame: portraitFrame,
                gaps: 0,
                orientation: .vertical
            ),
            state: &state
        )

        XCTAssertEqual(targetColumn.cachedHeight, 1600)
        XCTAssertTrue(targetColumn.isFullHeight)
        XCTAssertEqual(state.viewOffset, -100)
        let viewOriginAfter = state.containerPosition(
            at: state.activeColumnIndex,
            containers: columns,
            gap: 0,
            sizeKeyPath: \.cachedHeight
        ) + state.viewOffset
        XCTAssertEqual(viewOriginAfter, viewOriginBefore)
    }

    func testPortraitFullSpanHonorsAlwaysCenterPolicy() throws {
        let engine = NiriLayoutEngine()
        engine.centerFocusedColumn = .always
        let workspaceId = WorkspaceDescriptor.ID()
        let first = addWindow(engine, pid: 1_037, to: workspaceId)
        let second = addWindow(engine, pid: 1_037, windowId: 2, to: workspaceId, after: first)
        let portraitFrame = CGRect(x: 0, y: 0, width: 900, height: 1600)
        var state = ViewportState()
        _ = engine.calculateLayout(
            state: state,
            workspaceId: workspaceId,
            monitorFrame: portraitFrame,
            gaps: (horizontal: 0, vertical: 0),
            orientation: .vertical
        )
        let targetContainer = try XCTUnwrap(engine.column(of: second))
        state.activeColumnIndex = 1
        state.selectedNodeId = second.id
        state.jumpOffset(to: -100)

        engine.toggleContainerFullPrimarySpan(
            targetContainer,
            context: .init(
                workspaceId: workspaceId,
                motion: .disabled,
                workingFrame: portraitFrame,
                gaps: 0,
                orientation: .vertical
            ),
            state: &state
        )

        XCTAssertEqual(targetContainer.cachedHeight, 1600)
        XCTAssertEqual(state.viewOffset, 0)
    }

    func testPortraitColumnTransferReresolvesHeightForShorterTarget() throws {
        let engine = NiriLayoutEngine()
        let sourceWorkspaceId = WorkspaceDescriptor.ID()
        let targetWorkspaceId = WorkspaceDescriptor.ID()
        let movedWindow = addWindow(engine, pid: 1_034, to: sourceWorkspaceId)
        _ = addWindow(engine, pid: 1_035, to: targetWorkspaceId)
        let movedColumn = try XCTUnwrap(
            engine.findColumn(containing: movedWindow, in: sourceWorkspaceId)
        )
        movedColumn.height = .proportion(1)
        movedColumn.resolveAndCacheHeight(workingAreaHeight: 1_600, gaps: 0)
        XCTAssertEqual(movedColumn.cachedHeight, 1_600)

        var sourceState = ViewportState()
        var targetState = ViewportState()
        XCTAssertNotNil(
            engine.moveColumnToWorkspace(
                movedColumn,
                from: sourceWorkspaceId,
                to: NiriWorkspaceDestination(workspaceId: targetWorkspaceId, orientation: .vertical),
                sourceState: &sourceState,
                targetState: &targetState
            )
        )
        XCTAssertEqual(movedColumn.cachedHeight, 0)

        let targetFrame = CGRect(x: 0, y: 0, width: 900, height: 900)
        engine.ensureSelectionVisible(
            node: movedWindow,
            context: .init(
                workspaceId: targetWorkspaceId,
                motion: .disabled,
                workingFrame: targetFrame,
                gaps: 0,
                orientation: .vertical
            ),
            state: &targetState
        )

        XCTAssertEqual(movedColumn.cachedHeight, targetFrame.height)
        let frames = engine.calculateLayout(
            state: targetState,
            workspaceId: targetWorkspaceId,
            monitorFrame: targetFrame,
            gaps: (horizontal: 0, vertical: 0),
            orientation: .vertical
        )
        let movedFrame = try XCTUnwrap(frames[movedWindow.token])
        XCTAssertGreaterThanOrEqual(movedFrame.minY, targetFrame.minY)
        XCTAssertLessThanOrEqual(movedFrame.maxY, targetFrame.maxY)
    }
}
