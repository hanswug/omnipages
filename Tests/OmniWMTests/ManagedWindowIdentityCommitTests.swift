// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
@testable import OmniWM
import XCTest

/// An app may give a window a new identity. What we knew about the old one follows.
@MainActor
final class ManagedWindowIdentityCommitTests: XCTestCase {
    func testReplacementTakesOverWorkspaceScratchpadSlotAndPendingFocus() throws {
        let controller = WindowAdmissionTestSupport.controller(prefix: "OmniWMIdentityCommit")
        let workspaceId = try XCTUnwrap(
            WindowAdmissionTestSupport.workspace(named: "77", layoutType: .niri, controller: controller)
        )
        let oldToken = WindowToken(pid: 76_011, windowId: 76_111)
        let newToken = WindowToken(pid: 76_011, windowId: 76_112)
        _ = WindowAdmissionTestSupport.track(oldToken, in: workspaceId, controller: controller)
        let slot = try XCTUnwrap(ScratchpadIndex(2))
        XCTAssertTrue(controller.workspaceManager.setScratchpadMembership(oldToken, to: slot))
        _ = controller.intentLedger.beginManagedRequest(token: oldToken, workspaceId: workspaceId)

        let replacement = controller.axEventHandler.commitManagedWindowIdentityRebind(
            from: oldToken,
            to: newToken,
            axRef: WindowAdmissionTestSupport.axRef(for: newToken),
            managedReplacementMetadata: metadata(workspaceId: workspaceId)
        )

        XCTAssertEqual(replacement?.token, newToken)
        XCTAssertNil(controller.workspaceManager.entry(for: oldToken))
        XCTAssertEqual(controller.workspaceManager.entry(for: newToken)?.workspaceId, workspaceId)
        XCTAssertEqual(controller.workspaceManager.scratchpadIndex(for: newToken), slot)
        XCTAssertEqual(controller.workspaceManager.scratchpadMembers(in: slot), [newToken])
        XCTAssertEqual(controller.intentLedger.activeManagedRequest?.token, newToken)
    }

    func testReplacementAdmittedReadOnlyFloatsWhereItIs() throws {
        let controller = WindowAdmissionTestSupport.controller(prefix: "OmniWMIdentityCommitReadOnly")
        let workspaceId = try XCTUnwrap(
            WindowAdmissionTestSupport.workspace(named: "78", layoutType: .niri, controller: controller)
        )
        let oldToken = WindowToken(pid: 76_021, windowId: 76_121)
        let newToken = WindowToken(pid: 76_021, windowId: 76_122)
        _ = WindowAdmissionTestSupport.track(oldToken, in: workspaceId, controller: controller)
        let frame = CGRect(x: 120, y: 80, width: 640, height: 480)
        var replacementMetadata = metadata(workspaceId: workspaceId)
        replacementMetadata.readOnlyAdmissionFrame = frame

        let replacement = controller.axEventHandler.commitManagedWindowIdentityRebind(
            from: oldToken,
            to: newToken,
            axRef: WindowAdmissionTestSupport.axRef(for: newToken),
            managedReplacementMetadata: replacementMetadata
        )

        XCTAssertEqual(replacement?.mode, .floating)
        XCTAssertEqual(controller.workspaceManager.floatingState(for: newToken)?.lastFrame, frame)
    }

    private func metadata(workspaceId: WorkspaceDescriptor.ID) -> ManagedReplacementMetadata {
        ManagedReplacementMetadata(
            bundleId: "com.example.editor",
            workspaceId: workspaceId,
            mode: .tiling,
            role: nil,
            subrole: nil,
            title: nil,
            windowLevel: nil,
            parentWindowId: nil,
            frame: nil
        )
    }
}
