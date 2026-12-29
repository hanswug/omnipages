// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

extension NiriSettledEdgeTests {
    func testSettledDiffUsesOnlyVerifiedNativeSizesForMinimumEdge() throws {
        let fixture = makeFixture()
        let controller = WindowAdmissionTestSupport.controller()
        let handler = controller.niriLayoutHandler
        let token = fixture.tokens[fixture.fringeIndex]
        let frame = try XCTUnwrap(layout(fixture, isSettled: true).frames[token])
        let monitor = LayoutMonitorSnapshot(
            monitorId: .init(displayId: 991),
            displayId: 991,
            frame: fixture.area.viewFrame,
            visibleFrame: fixture.area.viewFrame,
            workingFrame: fixture.area.workingFrame,
            fullscreenLayoutFrame: fixture.area.viewFrame,
            scale: 2,
            orientation: .horizontal
        )
        func change(
            frame: CGRect,
            state: ViewportState? = fixture.state
        ) throws -> LayoutFrameChange {
            try XCTUnwrap(handler.layoutDiff(
                windows: [.init(token: token, constraints: .unconstrained, hiddenState: nil, layoutReason: .standard)],
                frames: [token: frame],
                hiddenHandles: [:],
                context: NiriLayoutDiffContext(
                    engine: fixture.engine,
                    workspaceId: fixture.workspaceId,
                    canRestoreHiddenWorkspaceWindows: true,
                    reassertHidden: true,
                    settledContext: state.map { (monitor, $0) }
                )
            ).frameChanges.first)
        }

        XCTAssertEqual(try change(frame: frame).frame, frame)
        XCTAssertEqual(try change(frame: frame).components, .all)
        for nativeWidth in [frame.width.rounded(.down), frame.width.rounded(.up)] {
            let native = CGRect(x: 100, y: frame.minY, width: nativeWidth, height: frame.height.rounded(.up))
            controller.axManager.confirmFrameWrite(for: token.windowId, frame: native)
            let settled = try change(frame: frame)
            XCTAssertEqual(settled.frame.maxX, fixture.area.viewFrame.minX + 1)
            XCTAssertEqual(settled.frame.size, native.size)
            XCTAssertEqual(settled.frame.maxY, frame.maxY)
            XCTAssertEqual(settled.components, .position)
            XCTAssertEqual(try change(frame: frame, state: nil).frame, frame)
            let partialFrame = frame.offsetBy(dx: 20, dy: 0)
            XCTAssertEqual(try change(frame: partialFrame).frame, partialFrame)
            var selected = fixture.state
            selected.selectedNodeId = fixture.engine.findNode(for: token, in: fixture.workspaceId)?.id
            XCTAssertEqual(try change(frame: frame, state: selected).frame, frame)
            var active = fixture.state
            active.activeColumnIndex = fixture.fringeIndex
            XCTAssertEqual(try change(frame: frame, state: active).frame, frame)
        }
        controller.axManager.confirmFrameWrite(for: token.windowId, frame: frame.insetBy(dx: -1, dy: 0))
        XCTAssertEqual(try change(frame: frame).frame, frame)
        XCTAssertEqual(try change(frame: frame).components, .all)
        XCTAssertEqual(try XCTUnwrap(layout(fixture, isSettled: true).frames[token]), frame)
    }
}
