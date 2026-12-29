// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

@MainActor
final class WorkspaceWrapAroundTests: XCTestCase {
    func testHotkeyNavigationStillWrapsWhenSwipesStop() throws {
        let fixture = try makeFixture(occupied: ["1", "2", "3"])
        let manager = fixture.controller.workspaceManager
        XCTAssertTrue(manager.setActiveWorkspace(try XCTUnwrap(fixture.ids["3"]), on: fixture.monitorId))

        fixture.controller.commandHandler.handleHotkeyInvocation(HotkeyInvocation(command: .workspace(.next)))
        XCTAssertEqual(manager.activeWorkspace(on: fixture.monitorId)?.name, "1")

        fixture.controller.commandHandler.handleHotkeyInvocation(HotkeyInvocation(command: .workspace(.previous)))
        XCTAssertEqual(manager.activeWorkspace(on: fixture.monitorId)?.name, "3")
    }

    @MainActor
    private struct Fixture {
        let controller: WMController
        let monitorId: Monitor.ID
        let ids: [String: WorkspaceDescriptor.ID]
    }

    private func makeFixture(
        occupied: Set<String>,
        hideEmpty: Bool = false
    ) throws -> Fixture {
        let controller = WindowAdmissionTestSupport.controller()
        let frame = CGRect(x: 0, y: 0, width: 1600, height: 900)
        let monitor = Monitor(
            id: .init(displayId: 1), displayId: 1, frame: frame, visibleFrame: frame, hasNotch: false, name: "Edge"
        )
        controller.settings.workspaces.configurations = ["1", "2", "3"].map { WorkspaceConfiguration(name: $0) }
        controller.settings.workspaceBar.hideEmptyWorkspaces = hideEmpty
        let manager = controller.workspaceManager
        manager.applyMonitorConfigurationChange([monitor])
        manager.applySettings()
        var ids: [String: WorkspaceDescriptor.ID] = [:]
        for (index, name) in ["1", "2", "3"].enumerated() {
            let id = try XCTUnwrap(manager.workspaceId(for: name, createIfMissing: true))
            ids[name] = id
            if occupied.contains(name) {
                _ = WindowAdmissionTestSupport.track(
                    WindowToken(pid: 981_001, windowId: 981_100 + index), in: id, controller: controller
                )
            }
        }
        XCTAssertTrue(manager.setActiveWorkspace(try XCTUnwrap(ids["1"]), on: monitor.id))
        return Fixture(controller: controller, monitorId: monitor.id, ids: ids)
    }
}
