// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

extension DwindleExcludedProjectionTests {
    @MainActor
    func testLayoutDiffProducesNoEffectsForExcludedTokens() {
        let handler = DwindleLayoutHandler(controller: nil)
        let engine = DwindleLayoutEngine()
        let workspaceId = WorkspaceDescriptor.ID()
        let visible = WindowToken(pid: 1, windowId: 1)
        let excluded = WindowToken(pid: 2, windowId: 2)
        _ = engine.addWindow(token: visible, to: workspaceId, activeWindowFrame: nil)
        _ = engine.addWindow(token: excluded, to: workspaceId, activeWindowFrame: nil)
        engine.setExcludedTokens([excluded], in: workspaceId)
        let frames = engine.calculateLayout(for: workspaceId, screen: screen)
        let windows = [visible, excluded].map {
            LayoutWindowSnapshot(
                token: $0,
                constraints: .unconstrained,
                hiddenState: HiddenState(
                    proportionalPosition: .zero,
                    referenceMonitorId: nil,
                    reason: .layoutTransient(.left)
                ),
                layoutReason: .standard
            )
        }

        let diff = handler.layoutDiff(
            windows: windows,
            frames: frames,
            context: .init(
                engine: engine,
                workspaceId: workspaceId,
                preferredHideSide: .left,
                canRestoreHiddenWorkspaceWindows: true,
                scale: 1,
                reassertHidden: true,
                pendingParkWindowIds: [excluded.windowId],
                animationTime: nil
            )
        )

        XCTAssertFalse(diff.frameChanges.contains { $0.token == excluded })
        XCTAssertFalse(diff.restoreChanges.contains { $0.token == excluded })
        XCTAssertFalse(diff.deferredHides.contains { $0.token == excluded })
        XCTAssertFalse(diff.visibilityChanges.contains { change in
            switch change {
            case let .show(token),
                 let .hide(token, _):
                token == excluded
            }
        })
    }
}
