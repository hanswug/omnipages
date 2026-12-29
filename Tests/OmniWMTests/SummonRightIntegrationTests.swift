// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class SummonRightIntegrationTests: XCTestCase {
    private struct Fixture {
        let controller: WMController
        let sourceWorkspaceId: WorkspaceDescriptor.ID
        let targetWorkspaceId: WorkspaceDescriptor.ID
        let sourceWorkspaceName: String
        let targetWorkspaceName: String
        let monitor: Monitor
        let targetToken: WindowToken
        let anchorToken: WindowToken
    }

    func testSummonRightInNiriPreservesSizingAndSelection() throws {
        let fixture = try makeFixture(layoutType: .niri, displayId: 78_301)
        let controller = fixture.controller
        let manager = controller.workspaceManager
        let engine = try XCTUnwrap(controller.niriEngine)

        _ = manager.focusWorkspace(named: fixture.sourceWorkspaceName)
        _ = manager.setManagedFocus(fixture.targetToken, in: fixture.sourceWorkspaceId, onMonitor: fixture.monitor.id)
        _ = manager.confirmManagedFocus(
            fixture.targetToken,
            in: fixture.sourceWorkspaceId,
            onMonitor: fixture.monitor.id,
            activateWorkspaceOnMonitor: true
        )
        XCTAssertEqual(
            controller.commandHandler.performCommand(.sizing(.setContainerPrimarySpan(.setProportion(50)))),
            .executed
        )
        let sourceNode = try XCTUnwrap(engine.findNode(for: fixture.targetToken, in: fixture.sourceWorkspaceId))
        let sourceColumn = try XCTUnwrap(engine.findColumn(containing: sourceNode, in: fixture.sourceWorkspaceId))
        XCTAssertEqual(sourceColumn.width, .proportion(0.5))
        XCTAssertTrue(sourceColumn.hasManualSingleWindowWidthOverride)

        focusAnchor(fixture)
        XCTAssertTrue(try summon(fixture))

        XCTAssertEqual(controller.workspaceManager.workspace(for: fixture.targetToken), fixture.targetWorkspaceId)

        let movedNode = try XCTUnwrap(engine.findNode(for: fixture.targetToken, in: fixture.targetWorkspaceId))
        let movedColumn = try XCTUnwrap(engine.findColumn(containing: movedNode, in: fixture.targetWorkspaceId))
        let anchorColumn = try XCTUnwrap(engine.findColumn(
            containing: try XCTUnwrap(engine.findNode(for: fixture.anchorToken, in: fixture.targetWorkspaceId)),
            in: fixture.targetWorkspaceId
        ))
        let columns = engine.columns(in: fixture.targetWorkspaceId)
        XCTAssertEqual(columns.firstIndex(where: { $0.id == movedColumn.id }), 1)
        XCTAssertNotEqual(movedColumn.id, anchorColumn.id)
        XCTAssertEqual(movedColumn.width, .proportion(0.5))
        XCTAssertTrue(movedColumn.hasManualSingleWindowWidthOverride)
        XCTAssertEqual(
            manager.niriViewportState(for: fixture.targetWorkspaceId).selectedNodeId,
            movedNode.id
        )
    }

    func testSummonRightAcrossWorkspacesInDwindleSelectsTheSummonedWindow() async throws {
        let fixture = try makeFixture(layoutType: .dwindle, displayId: 78_302)
        let controller = fixture.controller
        let engine = try XCTUnwrap(controller.dwindleEngine)

        XCTAssertTrue(try summon(fixture))
        await WindowAdmissionTestSupport.drainLayoutRefreshes(controller)

        XCTAssertEqual(controller.workspaceManager.workspace(for: fixture.targetToken), fixture.targetWorkspaceId)
        XCTAssertNotNil(engine.findNode(for: fixture.targetToken, in: fixture.targetWorkspaceId))
        XCTAssertEqual(engine.tileCount(in: fixture.sourceWorkspaceId), 0)
        XCTAssertEqual(engine.tileCount(in: fixture.targetWorkspaceId), 2)
        let currentEngine = try XCTUnwrap(controller.dwindleEngine)
        XCTAssertTrue(currentEngine === engine)
        XCTAssertEqual(currentEngine.activeToken(in: fixture.targetWorkspaceId), fixture.targetToken)
        XCTAssertEqual(controller.intentLedger.activeManagedRequest?.token, fixture.targetToken)
    }

    func testFloatingWindowCannotBeSummonedOrMoved() throws {
        for (layoutType, displayId) in [(LayoutType.niri, UInt32(78_308)), (.dwindle, 78_309)] {
            let fixture = try makeFixture(layoutType: layoutType, displayId: displayId)
            let controller = fixture.controller
            let manager = controller.workspaceManager
            manager.withEngineMutationScope {
                switch layoutType {
                case .dwindle:
                    controller.dwindleEngine?.removeWindow(token: fixture.targetToken, from: fixture.sourceWorkspaceId)
                case .niri,
                     .defaultLayout:
                    controller.niriEngine?.removeWindow(token: fixture.targetToken, in: fixture.sourceWorkspaceId)
                }
            }
            XCTAssertTrue(manager.setWindowMode(.floating, for: fixture.targetToken))

            let barTarget = try XCTUnwrap(
                controller.workspaceBarWindowMenuTarget(for: fixture.targetToken, title: "Floating")
            )
            XCTAssertTrue(barTarget.canMove)
            XCTAssertFalse(barTarget.canSummon)

            XCTAssertFalse(try summon(fixture))

            XCTAssertEqual(manager.workspace(for: fixture.targetToken), fixture.sourceWorkspaceId)
            XCTAssertEqual(manager.windowMode(for: fixture.targetToken), .floating)
        }
    }

    func testCrossWorkspaceDwindleSummonFocusIsSupersededByNewerIntent() async throws {
        let fixture = try makeFixture(layoutType: .dwindle, displayId: 78_307)
        let controller = fixture.controller
        let engine = try XCTUnwrap(controller.dwindleEngine)

        XCTAssertTrue(try summon(fixture))

        controller.focusWindow(fixture.anchorToken)

        await WindowAdmissionTestSupport.drainLayoutRefreshes(controller)

        XCTAssertEqual(controller.workspaceManager.workspace(for: fixture.targetToken), fixture.targetWorkspaceId)
        XCTAssertEqual(engine.activeToken(in: fixture.targetWorkspaceId), fixture.anchorToken)
        XCTAssertEqual(controller.intentLedger.activeManagedRequest?.token, fixture.anchorToken)
    }

    private func makeFixture(
        layoutType: LayoutType,
        displayId: UInt32
    ) throws -> Fixture {
        let controller = WindowAdmissionTestSupport.controller(prefix: "OmniWMSummonRight")
        let monitor = Monitor(
            id: .init(displayId: displayId),
            displayId: displayId,
            frame: CGRect(x: 0, y: 0, width: 1_200, height: 800),
            visibleFrame: CGRect(x: 0, y: 0, width: 1_200, height: 800),
            hasNotch: false,
            name: "Summon Right"
        )
        controller.workspaceManager.applyMonitorConfigurationChange([monitor])
        let sourceWorkspaceName = String(displayId % 1_000)
        let targetWorkspaceName = String(displayId % 1_000 + 1)
        let sourceWorkspaceId = try XCTUnwrap(
            WindowAdmissionTestSupport.workspace(
                named: sourceWorkspaceName,
                layoutType: layoutType,
                controller: controller
            )
        )
        let targetWorkspaceId = try XCTUnwrap(
            WindowAdmissionTestSupport.workspace(
                named: targetWorkspaceName,
                layoutType: layoutType,
                controller: controller
            )
        )

        if layoutType == .dwindle {
            controller.dwindleLayoutHandler.enableDwindleLayout()
        } else {
            controller.niriLayoutHandler.enableNiriLayout()
        }

        let targetToken = WindowToken(pid: pid_t(displayId) + 1, windowId: Int(displayId) + 101)
        let anchorToken = WindowToken(pid: pid_t(displayId) + 2, windowId: Int(displayId) + 102)
        _ = WindowAdmissionTestSupport.track(targetToken, in: sourceWorkspaceId, controller: controller)
        _ = WindowAdmissionTestSupport.track(anchorToken, in: targetWorkspaceId, controller: controller)

        switch layoutType {
        case .dwindle:
            let engine = try XCTUnwrap(controller.dwindleEngine)
            controller.workspaceManager.withEngineMutationScope {
                _ = engine.addWindow(token: targetToken, to: sourceWorkspaceId, activeWindowFrame: nil)
                _ = engine.addWindow(token: anchorToken, to: targetWorkspaceId, activeWindowFrame: nil)
            }
        case .defaultLayout,
             .niri:
            let engine = try XCTUnwrap(controller.niriEngine)
            controller.workspaceManager.withEngineMutationScope {
                _ = engine.addWindow(token: targetToken, to: sourceWorkspaceId, afterSelection: nil)
                _ = engine.addWindow(token: anchorToken, to: targetWorkspaceId, afterSelection: nil)
            }
        }

        let fixture = Fixture(
            controller: controller,
            sourceWorkspaceId: sourceWorkspaceId,
            targetWorkspaceId: targetWorkspaceId,
            sourceWorkspaceName: sourceWorkspaceName,
            targetWorkspaceName: targetWorkspaceName,
            monitor: monitor,
            targetToken: targetToken,
            anchorToken: anchorToken
        )
        focusAnchor(fixture)
        return fixture
    }

    private func focusAnchor(_ fixture: Fixture) {
        let manager = fixture.controller.workspaceManager
        _ = manager.focusWorkspace(named: fixture.targetWorkspaceName)
        _ = manager.setManagedFocus(fixture.anchorToken, in: fixture.targetWorkspaceId, onMonitor: fixture.monitor.id)
        _ = manager.confirmManagedFocus(
            fixture.anchorToken,
            in: fixture.targetWorkspaceId,
            onMonitor: fixture.monitor.id,
            activateWorkspaceOnMonitor: true
        )
    }

    private func summon(_ fixture: Fixture) throws -> Bool {
        let handle = try XCTUnwrap(fixture.controller.workspaceManager.handle(for: fixture.targetToken))
        return fixture.controller.windowActionHandler.summonWindowRight(
            handle: handle,
            anchorToken: fixture.anchorToken,
            anchorWorkspaceId: fixture.targetWorkspaceId
        )
    }
}
