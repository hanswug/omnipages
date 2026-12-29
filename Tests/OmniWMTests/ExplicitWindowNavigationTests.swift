// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class ExplicitWindowNavigationTests: XCTestCase {
    private struct Fixture {
        let controller: WMController
        let sourceWorkspaceId: WorkspaceDescriptor.ID
        let targetWorkspaceId: WorkspaceDescriptor.ID
        let monitor: Monitor
    }

    func testNavigatesToAWindowOnAnotherWorkspaceInNiri() throws {
        let fixture = try makeFixture(layoutType: .niri, displayId: 77_101)
        let controller = fixture.controller
        controller.niriLayoutHandler.enableNiriLayout()

        let targetToken = WindowToken(pid: 77_201, windowId: 77_301)
        _ = WindowAdmissionTestSupport.track(
            targetToken,
            in: fixture.targetWorkspaceId,
            controller: controller
        )
        let engine = try XCTUnwrap(controller.niriEngine)
        let node = engine.addWindow(token: targetToken, to: fixture.targetWorkspaceId, afterSelection: nil)
        let handle = try XCTUnwrap(controller.workspaceManager.handle(for: targetToken))

        XCTAssertTrue(controller.windowActionHandler.navigateToExplicitlySelectedWindow(handle: handle))

        XCTAssertEqual(
            controller.workspaceManager.activeWorkspace(on: fixture.monitor.id)?.id,
            fixture.targetWorkspaceId
        )
        XCTAssertEqual(
            controller.workspaceManager.niriViewportState(for: fixture.targetWorkspaceId).selectedNodeId,
            node.id
        )
    }

    func testNavigatingToAWindowOfAHiddenAppAsksForTheAppFirst() throws {
        let fixture = try makeFixture(layoutType: .niri, displayId: 77_103)
        let controller = fixture.controller
        let hiddenToken = WindowToken(pid: 77_401, windowId: 77_501)
        _ = WindowAdmissionTestSupport.track(hiddenToken, in: fixture.sourceWorkspaceId, controller: controller)
        _ = controller.workspaceManager.setAppHidden(true, pid: hiddenToken.pid, source: .service)
        let handle = try XCTUnwrap(controller.workspaceManager.handle(for: hiddenToken))
        let handler = WindowActionHandler(
            controller: controller,
            requestApplicationUnhide: { _ in .requestReportedSent }
        )

        XCTAssertTrue(handler.navigateToExplicitlySelectedWindow(handle: handle))
        XCTAssertTrue(controller.workspaceManager.isAppHidden(pid: hiddenToken.pid))
        let intent = try XCTUnwrap(controller.intentLedger.openAppRevealFocusIntent(pid: hiddenToken.pid))
        XCTAssertEqual(intent.payload.token, hiddenToken)
        XCTAssertEqual(intent.payload.workspaceId, fixture.sourceWorkspaceId)
    }

    func testNavigatingActivatesTheExactGroupedDwindleWindow() throws {
        let fixture = try makeFixture(layoutType: .dwindle, displayId: 77_102)
        let controller = fixture.controller
        controller.dwindleLayoutHandler.enableDwindleLayout()

        let groupedToken = WindowToken(pid: 77_211, windowId: 77_311)
        let activeToken = WindowToken(pid: 77_212, windowId: 77_312)
        _ = WindowAdmissionTestSupport.track(groupedToken, in: fixture.targetWorkspaceId, controller: controller)
        _ = WindowAdmissionTestSupport.track(activeToken, in: fixture.targetWorkspaceId, controller: controller)
        let engine = try XCTUnwrap(controller.dwindleEngine)
        let screen = fixture.monitor.visibleFrame
        controller.workspaceManager.withEngineMutationScope {
            _ = engine.addWindow(token: groupedToken, to: fixture.targetWorkspaceId, activeWindowFrame: nil)
            _ = engine.addWindow(token: activeToken, to: fixture.targetWorkspaceId, activeWindowFrame: nil)
            _ = engine.calculateLayout(for: fixture.targetWorkspaceId, screen: screen)
            XCTAssertTrue(engine.groupWindow(direction: .left, in: fixture.targetWorkspaceId))
            _ = engine.calculateLayout(for: fixture.targetWorkspaceId, screen: screen)
        }
        controller.layoutRefreshController.resetState()
        XCTAssertEqual(engine.activeToken(in: fixture.targetWorkspaceId), activeToken)
        let groupedEntry = try XCTUnwrap(controller.workspaceManager.entry(for: groupedToken))
        let groupedHandle = try XCTUnwrap(controller.workspaceManager.handle(for: groupedToken))
        XCTAssertEqual(groupedEntry.workspaceId, fixture.targetWorkspaceId)
        XCTAssertEqual(controller.workspaceManager.entry(for: groupedHandle)?.workspaceId, fixture.targetWorkspaceId)
        XCTAssertEqual(controller.workspaceManager.activeLayoutKind(for: fixture.targetWorkspaceId), .dwindle)
        XCTAssertFalse(controller.workspaceManager.isAppHidden(pid: groupedToken.pid))

        XCTAssertTrue(controller.windowActionHandler.navigateToExplicitlySelectedWindow(handle: groupedHandle))

        XCTAssertEqual(
            controller.workspaceManager.activeWorkspace(on: fixture.monitor.id)?.id,
            fixture.targetWorkspaceId
        )
        XCTAssertEqual(engine.activeToken(in: fixture.targetWorkspaceId), groupedToken)
    }

    private func makeFixture(layoutType: LayoutType, displayId: UInt32) throws -> Fixture {
        let controller = WindowAdmissionTestSupport.controller(prefix: "OmniWMExplicitNavigation")
        let monitor = Monitor(
            id: .init(displayId: displayId),
            displayId: displayId,
            frame: CGRect(x: 0, y: 0, width: 1_200, height: 800),
            visibleFrame: CGRect(x: 0, y: 0, width: 1_200, height: 800),
            hasNotch: false,
            name: "Explicit Navigation"
        )
        controller.workspaceManager.applyMonitorConfigurationChange([monitor])
        _ = try XCTUnwrap(
            WindowAdmissionTestSupport.workspace(
                named: "771",
                layoutType: layoutType,
                controller: controller
            )
        )
        let sourceWorkspaceId = try XCTUnwrap(
            controller.workspaceManager.workspaceId(for: "771", createIfMissing: false)
        )
        let targetWorkspaceId = try XCTUnwrap(
            WindowAdmissionTestSupport.workspace(
                named: "772",
                layoutType: layoutType,
                controller: controller
            )
        )
        _ = controller.workspaceManager.focusWorkspace(named: "771")
        return Fixture(
            controller: controller,
            sourceWorkspaceId: sourceWorkspaceId,
            targetWorkspaceId: targetWorkspaceId,
            monitor: monitor
        )
    }
}
