// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

extension NiriHiddenAppProjectionTests {
    func testExcludedLayoutDiffProducesNoEffects() {
        let handler = NiriLayoutHandler(controller: nil)
        let engine = NiriLayoutEngine()
        let workspaceId = WorkspaceDescriptor.ID()
        let token = WindowToken(pid: 699, windowId: 1)
        let window = LayoutWindowSnapshot(
            token: token,
            constraints: .unconstrained,
            hiddenState: HiddenState(
                proportionalPosition: .zero,
                referenceMonitorId: nil,
                reason: .workspaceInactive
            ),
            layoutReason: .standard
        )

        let diff = handler.layoutDiff(
            windows: [window],
            frames: [token: workingFrame],
            hiddenHandles: [token: .left],
            context: NiriLayoutDiffContext(
                engine: engine,
                workspaceId: workspaceId,
                canRestoreHiddenWorkspaceWindows: true,
                reassertHidden: true,
                excludedTokens: [token],
                pendingParkWindowIds: [token.windowId]
            )
        )

        XCTAssertTrue(diff.frameChanges.isEmpty)
        XCTAssertTrue(diff.visibilityChanges.isEmpty)
        XCTAssertTrue(diff.restoreChanges.isEmpty)
        XCTAssertTrue(diff.deferredHides.isEmpty)
    }
}
