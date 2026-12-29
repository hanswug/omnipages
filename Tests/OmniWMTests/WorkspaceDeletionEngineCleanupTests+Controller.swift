// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import ApplicationServices
import CoreGraphics
import Foundation
@testable import OmniWM
import XCTest

extension WorkspaceDeletionEngineCleanupTests {
    func testDeletingEmptiedWorkspaceRemovesNiriEngineState() throws {
        let controller = makeController()
        controller.niriLayoutHandler.enableNiriLayout()
        let engine = try XCTUnwrap(controller.niriEngine)
        let workspaceId = try makeTransientWorkspace(named: "97", controller: controller)
        let token = WindowToken(pid: 900, windowId: 1)
        let frame = CGRect(x: 0, y: 0, width: 1600, height: 900)
        let monitor = Monitor(
            id: Monitor.ID(displayId: 900),
            displayId: 900,
            frame: frame,
            visibleFrame: frame,
            hasNotch: false,
            name: "Cleanup"
        )
        controller.workspaceManager.withEngineMutationScope {
            _ = engine.addWindow(token: token, to: workspaceId, afterSelection: nil)
            engine.syncWorkspaceAssignments([(workspaceId: workspaceId, monitor: monitor)])
        }
        let niriMonitor = try XCTUnwrap(engine.monitor(for: monitor.id))
        XCTAssertNotNil(engine.root(for: workspaceId))
        XCTAssertTrue(niriMonitor.containsWorkspace(workspaceId))

        removeTransientWorkspace(named: "97", controller: controller)

        XCTAssertNil(controller.workspaceManager.workspaceId(named: "97"))
        XCTAssertNil(engine.root(for: workspaceId))
        XCTAssertNil(engine.findNode(for: token, in: workspaceId))
        XCTAssertFalse(niriMonitor.containsWorkspace(workspaceId))
    }

    func testDeletingEmptiedWorkspaceRemovesDwindleEngineState() throws {
        let controller = makeController()
        controller.dwindleLayoutHandler.enableDwindleLayout()
        let engine = try XCTUnwrap(controller.dwindleEngine)
        let workspaceId = try makeTransientWorkspace(named: "98", controller: controller)
        let token = WindowToken(pid: 901, windowId: 1)
        controller.workspaceManager.withEngineMutationScope {
            engine.addWindow(token: token, to: workspaceId, activeWindowFrame: nil)
        }
        XCTAssertNotNil(engine.root(for: workspaceId))

        removeTransientWorkspace(named: "98", controller: controller)

        XCTAssertNil(controller.workspaceManager.workspaceId(named: "98"))
        XCTAssertNil(engine.root(for: workspaceId))
        XCTAssertNil(engine.findNode(for: token, in: workspaceId))
        XCTAssertNil(engine.selectedNode(in: workspaceId))
        XCTAssertEqual(engine.windowCount(in: workspaceId), 0)
    }

    func testWorldViewFullscreenQueryIgnoresDormantEngineState() throws {
        let controller = makeController()
        controller.niriLayoutHandler.enableNiriLayout()
        controller.dwindleLayoutHandler.enableDwindleLayout()
        let niriEngine = try XCTUnwrap(controller.niriEngine)
        let dwindleEngine = try XCTUnwrap(controller.dwindleEngine)
        let niriWorkspaceId = try makeTransientWorkspace(named: "95", layoutType: .niri, controller: controller)
        let dwindleWorkspaceId = try makeTransientWorkspace(named: "96", layoutType: .dwindle, controller: controller)
        let quietDwindleWorkspaceId = try makeTransientWorkspace(
            named: "94",
            layoutType: .dwindle,
            controller: controller
        )
        let niriToken = addManagedWindow(pid: 911, windowId: 1, to: niriWorkspaceId, controller: controller)
        let dwindleToken = addManagedWindow(pid: 912, windowId: 2, to: dwindleWorkspaceId, controller: controller)
        let quietToken = addManagedWindow(pid: 917, windowId: 3, to: quietDwindleWorkspaceId, controller: controller)

        controller.workspaceManager.withEngineMutationScope {
            _ = niriEngine.addWindow(token: niriToken, to: niriWorkspaceId, afterSelection: nil)
            dwindleEngine.addWindow(token: niriToken, to: niriWorkspaceId, activeWindowFrame: nil)
            _ = dwindleEngine.toggleFullscreen(in: niriWorkspaceId)
            dwindleEngine.addWindow(token: dwindleToken, to: dwindleWorkspaceId, activeWindowFrame: nil)
            _ = dwindleEngine.toggleFullscreen(in: dwindleWorkspaceId)
            _ = niriEngine.addWindow(token: dwindleToken, to: dwindleWorkspaceId, afterSelection: nil)
            dwindleEngine.addWindow(token: quietToken, to: quietDwindleWorkspaceId, activeWindowFrame: nil)
            let staleNiriNode = niriEngine.addWindow(
                token: quietToken,
                to: quietDwindleWorkspaceId,
                afterSelection: nil
            )
            staleNiriNode.sizingMode = .fullscreen
        }

        let world = WorldView(controller: controller)
        XCTAssertTrue(dwindleEngine.isWindowFullscreen(niriToken, in: niriWorkspaceId))
        XCTAssertFalse(niriEngine.isWindowFullscreen(niriToken, in: niriWorkspaceId))
        XCTAssertFalse(world.isWindowFullscreenInLayout(niriToken))
        XCTAssertTrue(dwindleEngine.isWindowFullscreen(dwindleToken, in: dwindleWorkspaceId))
        XCTAssertFalse(niriEngine.isWindowFullscreen(dwindleToken, in: dwindleWorkspaceId))
        XCTAssertTrue(world.isWindowFullscreenInLayout(dwindleToken))
        XCTAssertTrue(niriEngine.isWindowFullscreen(quietToken, in: quietDwindleWorkspaceId))
        XCTAssertFalse(dwindleEngine.isWindowFullscreen(quietToken, in: quietDwindleWorkspaceId))
        XCTAssertFalse(world.isWindowFullscreenInLayout(quietToken))
    }

    private func makeTransientWorkspace(
        named name: String,
        layoutType: LayoutType = .defaultLayout,
        controller: WMController
    ) throws -> WorkspaceDescriptor.ID {
        controller.settings.workspaces.configurations.append(WorkspaceConfiguration(name: name, layoutType: layoutType))
        controller.workspaceManager.applySettings()
        return try XCTUnwrap(controller.workspaceManager.workspaceId(named: name))
    }

    private func addManagedWindow(
        pid: pid_t,
        windowId: Int,
        to workspaceId: WorkspaceDescriptor.ID,
        controller: WMController
    ) -> WindowToken {
        controller.workspaceManager.addWindow(
            AXWindowRef(element: AXUIElementCreateApplication(pid), windowId: windowId),
            pid: pid,
            windowId: windowId,
            to: workspaceId
        )
    }

    private func removeTransientWorkspace(named name: String, controller: WMController) {
        controller.settings.workspaces.configurations.removeAll { $0.name == name }
        controller.workspaceManager.applySettings()
    }

    private func makeController() -> WMController {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniWMWorkspaceDeletionTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock {
            if FileManager.default.fileExists(atPath: root.path) {
                try FileManager.default.removeItem(at: root)
            }
        }
        let settings = SettingsStore(
            persistence: SettingsFilePersistence(
                directory: root.appendingPathComponent("config", isDirectory: true),
                startWatching: false,
                deferSaves: false
            ),
            runtimeState: RuntimeStateStore(
                directory: root.appendingPathComponent("state", isDirectory: true),
                deferSaves: false
            ),
            autosaveEnabled: false
        )
        return WMController(
            settings: settings,
            windowFocusOperations: WindowFocusOperations(
                activateApp: { _ in },
                focusSpecificWindow: { _, _, _ in },
                raiseWindow: { _ in }
            )
        )
    }
}
