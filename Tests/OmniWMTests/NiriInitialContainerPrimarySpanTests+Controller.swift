// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import ApplicationServices
import CoreGraphics
import Foundation
@testable import OmniWM
import XCTest

extension NiriInitialContainerPrimarySpanTests {
    @MainActor
    func testHandlerSeedsAdmissionWidthBeforeFirstConstraintResolutionAndLeavesLiveStateUntouched() throws {
        let controller = makeController()
        let monitor = Monitor(
            id: .init(displayId: 78_310),
            displayId: 78_310,
            frame: CGRect(x: 0, y: 0, width: 1_200, height: 800),
            visibleFrame: CGRect(x: 0, y: 0, width: 1_200, height: 800),
            hasNotch: false,
            name: "Niri Initial Span"
        )
        controller.workspaceManager.applyMonitorConfigurationChange([monitor])
        let workspaceId = try XCTUnwrap(
            controller.workspaceManager.workspaceId(for: "1", createIfMissing: true)
        )
        XCTAssertEqual(controller.workspaceManager.monitor(for: workspaceId)?.id, monitor.id)
        controller.settings.monitors.updateOrientationSettings(
            MonitorOrientationSettings(
                monitorName: monitor.name,
                monitorDisplayId: monitor.displayId,
                orientation: .horizontal
            ),
            for: monitor
        )
        _ = controller.workspaceManager.focusWorkspace(named: "1")
        controller.niriLayoutHandler.enableNiriLayout()
        let token = controller.workspaceManager.addWindow(
            AXWindowRef(element: AXUIElementCreateApplication(283), windowId: 10),
            pid: 283,
            windowId: 10,
            to: workspaceId,
            ruleEffects: ManagedWindowRuleEffects(
                minWidth: 700,
                minHeight: nil
            ),
            admissionHints: ManagedWindowAdmissionHints(initialNiriContainerPrimarySpan: 0.25)
        )

        let firstPlans = controller.workspaceManager.withEngineMutationScope {
            controller.niriLayoutHandler.layoutWithNiriEngine(activeWorkspaces: [workspaceId])
        }
        let engine = try XCTUnwrap(controller.niriEngine)
        let column = try XCTUnwrap(
            engine.findNode(for: token, in: workspaceId).flatMap { engine.column(of: $0) }
        )
        let initialState = engine.initialContainerSizingState(for: 0.25)

        XCTAssertFalse(firstPlans.isEmpty)
        XCTAssertEqual(column.width, .proportion(0.25))
        XCTAssertEqual(column.height, .proportion(0.25))
        XCTAssertEqual(engine.containerSizingState(for: token, in: workspaceId), initialState)
        XCTAssertEqual(column.cachedWidth, 700)

        column.width = .fixed(720)
        column.presetWidthIdx = nil
        column.isFullWidth = true
        column.savedWidth = .proportion(0.25)
        column.hasManualSingleWindowWidthOverride = true
        column.cachedWidth = 720
        let liveState = try XCTUnwrap(engine.containerSizingState(for: token, in: workspaceId))

        _ = controller.workspaceManager.withEngineMutationScope {
            controller.niriLayoutHandler.layoutWithNiriEngine(activeWorkspaces: [workspaceId])
        }

        XCTAssertEqual(engine.containerSizingState(for: token, in: workspaceId), liveState)
        XCTAssertEqual(column.cachedWidth, 720)
    }

    @MainActor
    private func makeController() -> WMController {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "OmniWMNiriInitialContainerPrimarySpanTests-\(UUID().uuidString)",
                isDirectory: true
            )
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
