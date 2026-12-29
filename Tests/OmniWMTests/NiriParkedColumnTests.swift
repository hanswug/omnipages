// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class NiriParkedColumnTests: XCTestCase {
    private struct Fixture {
        let engine: NiriLayoutEngine
        let workspaceId: WorkspaceDescriptor.ID
        let frame: CGRect
        let gap: CGFloat
        var tokens: [WindowToken]
        var state: ViewportState

        func window(_ index: Int) -> NiriWindow {
            engine.findNode(for: tokens[index], in: workspaceId)!
        }

        func column(_ index: Int) -> NiriContainer {
            engine.findColumn(containing: window(index), in: workspaceId)!
        }
    }

    func testAParkedColumnTakesAWidthChangeInOneStep() {
        let fixture = makeFixture(widths: [0.5, 0.5, 0.5])
        let parked = fixture.column(0)
        let shown = fixture.column(1)
        let start = parked.cachedWidth
        parked.isParked = true
        let target = start + 100
        let startTime: TimeInterval = 0
        for column in [parked, shown] {
            column.widthAnimation = SpringAnimation(
                from: Double(start), to: Double(target), startTime: startTime, config: .default
            )
            column.targetWidth = target
        }

        _ = fixture.engine.tickAllColumnAnimations(in: fixture.workspaceId, at: startTime)

        XCTAssertEqual(parked.cachedWidth, target)
        XCTAssertFalse(parked.hasWidthAnimationRunning)
        XCTAssertEqual(shown.cachedWidth, start)
        XCTAssertTrue(shown.hasWidthAnimationRunning)
    }

    func testOnlyAColumnHiddenOffScreenIsParked() {
        let fixture = makeFixture(widths: [0.5, 0.5, 0.5, 0.5])
        var result = LayoutResult(frames: [:], hiddenHandles: [:])
        let monitor = HiddenPlacementMonitorContext(
            id: .init(displayId: 95), frame: fixture.frame, visibleFrame: fixture.frame
        )
        fixture.engine.calculateLayoutInto(
            result: &result, state: fixture.state, workspaceId: fixture.workspaceId,
            geometry: NiriLayoutGeometry(
                workingArea: WorkingAreaContext(workingFrame: fixture.frame, viewFrame: fixture.frame, scale: 1),
                gaps: LayoutGaps(horizontal: fixture.gap, vertical: fixture.gap), orientation: .horizontal
            ),
            animationTime: 0, hiddenPlacementMonitor: monitor, hiddenPlacementMonitors: [monitor],
            isSettled: true, recordsPresentationGeometry: true
        )

        XCTAssertFalse(fixture.column(0).isParked)
        XCTAssertTrue(fixture.column(3).isParked)
    }

    private func makeFixture(widths: [CGFloat]) -> Fixture {
        let engine = NiriLayoutEngine()
        engine.centerFocusedColumn = .onOverflow
        engine.policies.keepsStripEndsOnScreen = true
        let workspaceId = WorkspaceDescriptor.ID()
        let frame = CGRect(x: 0, y: 0, width: 1_500, height: 900)
        let monitor = Monitor(
            id: Monitor.ID(displayId: 95), displayId: 95, frame: frame, visibleFrame: frame,
            hasNotch: false, backingScale: 1, name: "Edge peeks"
        )
        engine.syncWorkspaceAssignments(
            [(workspaceId: workspaceId, monitor: monitor)],
            orientations: [monitor.id: .horizontal]
        )
        let tokens = widths.indices.map { WindowToken(pid: 951, windowId: $0 + 1) }
        var previous: NiriWindow?
        for token in tokens {
            previous = engine.addWindow(token: token, to: workspaceId, afterSelection: previous?.id)
        }
        for (column, width) in zip(engine.columns(in: workspaceId), widths) {
            column.width = .proportion(width)
            column.invalidateCachedPrimarySpan(orientation: .horizontal)
        }
        let gap: CGFloat = 12
        engine.resolvePrimaryContainerSpans(in: workspaceId, workingFrame: frame, gaps: gap, orientation: .horizontal)
        let active = engine.findNode(for: tokens[0], in: workspaceId)!
        var state = ViewportState(selectedNodeId: active.id)
        state.activeColumnIndex = 0
        state.jumpOffset(to: -gap)
        return Fixture(
            engine: engine, workspaceId: workspaceId, frame: frame, gap: gap,
            tokens: tokens, state: state
        )
    }
}
