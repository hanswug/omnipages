// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation
@testable import OmniWM
import XCTest

extension NiriScrollVisibilityTests {
    func testLayoutDiffReassertsHideOnSettlePass() {
        let handler = NiriLayoutHandler(controller: nil)
        let engine = NiriLayoutEngine()
        let token = WindowToken(pid: 1, windowId: 1)
        let window = LayoutWindowSnapshot(
            token: token,
            constraints: WindowSizeConstraints(minSize: .zero, maxSize: .zero, isFixed: false),
            hiddenState: HiddenState(
                proportionalPosition: .zero,
                referenceMonitorId: nil,
                reason: .layoutTransient(.left)
            ),
            layoutReason: .standard
        )

        let steady = handler.layoutDiff(
            windows: [window],
            frames: [:],
            hiddenHandles: [token: .left],
            context: NiriLayoutDiffContext(
                engine: engine,
                workspaceId: WorkspaceDescriptor.ID(),
                canRestoreHiddenWorkspaceWindows: true,
                reassertHidden: false
            )
        )
        XCTAssertTrue(steady.visibilityChanges.isEmpty)

        let settle = handler.layoutDiff(
            windows: [window],
            frames: [:],
            hiddenHandles: [token: .left],
            context: NiriLayoutDiffContext(
                engine: engine,
                workspaceId: WorkspaceDescriptor.ID(),
                canRestoreHiddenWorkspaceWindows: true,
                reassertHidden: true
            )
        )
        XCTAssertEqual(settle.visibilityChanges.count, 1)
        guard case let .hide(hiddenToken, side) = settle.visibilityChanges[0] else {
            return XCTFail("expected hide re-assertion on settle pass")
        }
        XCTAssertEqual(hiddenToken, token)
        XCTAssertEqual(side, .left)
    }

    func testLayoutDiffReemitsHideForPendingPark() {
        let handler = NiriLayoutHandler(controller: nil)
        let engine = NiriLayoutEngine()
        let token = WindowToken(pid: 1, windowId: 1)
        let window = LayoutWindowSnapshot(
            token: token,
            constraints: WindowSizeConstraints(minSize: .zero, maxSize: .zero, isFixed: false),
            hiddenState: HiddenState(
                proportionalPosition: .zero,
                referenceMonitorId: nil,
                reason: .layoutTransient(.left)
            ),
            layoutReason: .standard
        )

        let pending = handler.layoutDiff(
            windows: [window],
            frames: [:],
            hiddenHandles: [token: .left],
            context: NiriLayoutDiffContext(
                engine: engine,
                workspaceId: WorkspaceDescriptor.ID(),
                canRestoreHiddenWorkspaceWindows: true,
                reassertHidden: false,
                pendingParkWindowIds: [token.windowId]
            )
        )
        XCTAssertEqual(pending.visibilityChanges.count, 1)
        guard case let .hide(pendingToken, pendingSide) = pending.visibilityChanges[0] else {
            return XCTFail("expected hide re-emission for pending park")
        }
        XCTAssertEqual(pendingToken, token)
        XCTAssertEqual(pendingSide, .left)

        let confirmed = handler.layoutDiff(
            windows: [window],
            frames: [:],
            hiddenHandles: [token: .left],
            context: NiriLayoutDiffContext(
                engine: engine,
                workspaceId: WorkspaceDescriptor.ID(),
                canRestoreHiddenWorkspaceWindows: true,
                reassertHidden: false,
                pendingParkWindowIds: [999]
            )
        )
        XCTAssertTrue(confirmed.visibilityChanges.isEmpty)
    }

    func testLayoutDiffWithholdsShowWithoutPlacementFrame() {
        let handler = NiriLayoutHandler(controller: nil)
        let engine = NiriLayoutEngine()
        let token = WindowToken(pid: 1, windowId: 1)
        let window = LayoutWindowSnapshot(
            token: token,
            constraints: WindowSizeConstraints(minSize: .zero, maxSize: .zero, isFixed: false),
            hiddenState: HiddenState(
                proportionalPosition: .zero,
                referenceMonitorId: nil,
                reason: .layoutTransient(.left)
            ),
            layoutReason: .standard
        )

        let withoutFrame = handler.layoutDiff(
            windows: [window],
            frames: [:],
            hiddenHandles: [:],
            context: NiriLayoutDiffContext(
                engine: engine,
                workspaceId: WorkspaceDescriptor.ID(),
                canRestoreHiddenWorkspaceWindows: true,
                reassertHidden: false
            )
        )
        XCTAssertTrue(withoutFrame.visibilityChanges.isEmpty)

        let withFrame = handler.layoutDiff(
            windows: [window],
            frames: [token: CGRect(x: 100, y: 16, width: 500, height: 500)],
            hiddenHandles: [:],
            context: NiriLayoutDiffContext(
                engine: engine,
                workspaceId: WorkspaceDescriptor.ID(),
                canRestoreHiddenWorkspaceWindows: true,
                reassertHidden: false
            )
        )
        XCTAssertEqual(withFrame.visibilityChanges.count, 1)
        guard case let .show(shownToken) = withFrame.visibilityChanges[0] else {
            return XCTFail("expected show once a placement frame exists")
        }
        XCTAssertEqual(shownToken, token)
        XCTAssertEqual(withFrame.frameChanges.count, 1)
    }

    func testLayoutDiffProjectsEverySuspendedSlotWithExactVisibility() throws {
        let handler = NiriLayoutHandler(controller: nil)
        let engine = NiriLayoutEngine()
        let workspaceId = WorkspaceDescriptor.ID()
        let visibleToken = WindowToken(pid: 31, windowId: 41)
        let hiddenToken = WindowToken(pid: 32, windowId: 42)
        let visibleOriginalToken = WindowToken(pid: 31, windowId: 401)
        let hiddenOriginalToken = WindowToken(pid: 32, windowId: 402)
        let visibleFrame = CGRect(x: 100.5, y: 200.5, width: 320, height: 240)
        let hiddenFrame = CGRect(x: -320, y: 200.5, width: 320, height: 240)
        let windows = [
            LayoutWindowSnapshot(
                token: visibleToken,
                constraints: .unconstrained,
                hiddenState: nil,
                layoutReason: .nativeFullscreen,
                nativeFullscreenOriginalToken: visibleOriginalToken
            ),
            LayoutWindowSnapshot(
                token: hiddenToken,
                constraints: .unconstrained,
                hiddenState: nil,
                layoutReason: .nativeFullscreen,
                nativeFullscreenOriginalToken: hiddenOriginalToken
            )
        ]

        let diff = handler.layoutDiff(
            windows: windows,
            frames: [visibleToken: visibleFrame, hiddenToken: hiddenFrame],
            hiddenHandles: [hiddenToken: .left],
            context: NiriLayoutDiffContext(
                engine: engine,
                workspaceId: workspaceId,
                canRestoreHiddenWorkspaceWindows: true,
                reassertHidden: false
            )
        )

        XCTAssertTrue(diff.frameChanges.isEmpty)
        XCTAssertEqual(diff.nativeFullscreenSlots.count, 2)
        let visible = try XCTUnwrap(diff.nativeFullscreenSlots[visibleOriginalToken])
        XCTAssertEqual(visible.currentToken, visibleToken)
        XCTAssertEqual(visible.frame, visibleFrame)
        XCTAssertTrue(visible.visible)
        let hidden = try XCTUnwrap(diff.nativeFullscreenSlots[hiddenOriginalToken])
        XCTAssertEqual(hidden.currentToken, hiddenToken)
        XCTAssertEqual(hidden.frame, hiddenFrame)
        XCTAssertFalse(hidden.visible)
    }
}
