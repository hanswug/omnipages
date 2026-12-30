// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import ApplicationServices
import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class HiddenScratchpadFocusTests: XCTestCase {
    func testClosingTheScratchpadOnAnEmptyWorkspaceTakesTheKeyboardFromIt() throws {
        let fixture = try makeFixture()
        let pad = addWindow(id: 981_101, mode: .floating, to: fixture)
        XCTAssertTrue(fixture.manager.setScratchpadMembership(pad, to: 1))
        fixture.manager.setRevealedScratchpad(1)
        focus(pad, in: fixture)

        let entry = try XCTUnwrap(fixture.manager.entry(for: pad))
        _ = fixture.controller.hideScratchpadMembers([entry], fallbackMonitor: fixture.monitor)

        XCTAssertEqual(fixture.keyboard.taken, 1)
        XCTAssertNil(fixture.manager.selectedManagedToken)
    }

    func testClosingTheScratchpadNextToAWindowGivesThatWindowTheKeyboard() throws {
        let fixture = try makeFixture()
        let tiled = addWindow(id: 981_201, mode: .tiling, to: fixture)
        let pad = addWindow(id: 981_202, mode: .floating, to: fixture)
        XCTAssertTrue(fixture.manager.setScratchpadMembership(pad, to: 1))
        fixture.manager.setRevealedScratchpad(1)
        focus(pad, in: fixture)

        let entry = try XCTUnwrap(fixture.manager.entry(for: pad))
        _ = fixture.controller.hideScratchpadMembers([entry], fallbackMonitor: fixture.monitor)

        XCTAssertEqual(fixture.keyboard.taken, 0)
        XCTAssertEqual(fixture.controller.intentLedger.activeManagedRequest?.token, tiled)
    }

    func testAHiddenScratchpadBroughtForwardAfterTheLastAppQuitDoesNotKeepTheKeyboard() throws {
        let fixture = try makeFixture()
        let last = addWindow(id: 981_301, mode: .tiling, to: fixture)
        let pad = addHiddenScratchpad(id: 981_302, to: fixture)
        focus(last, in: fixture)

        fixture.controller.axEventHandler.handleAppTerminated(pid: last.pid)
        XCTAssertEqual(fixture.keyboard.taken, 0)
        try activate(pad, in: fixture)

        XCTAssertEqual(fixture.keyboard.taken, 1)
        XCTAssertNotEqual(fixture.manager.selectedManagedToken, pad)
    }

    func testTheOtherOrderOfQuitAndActivationEndsTheSame() throws {
        let fixture = try makeFixture()
        let last = addWindow(id: 981_401, mode: .tiling, to: fixture)
        let pad = addHiddenScratchpad(id: 981_402, to: fixture)
        focus(last, in: fixture)

        try activate(pad, in: fixture)
        XCTAssertEqual(fixture.keyboard.taken, 0)
        fixture.controller.axEventHandler.handleAppTerminated(pid: last.pid)

        XCTAssertEqual(fixture.keyboard.taken, 1)
        XCTAssertNotEqual(fixture.manager.selectedManagedToken, pad)
    }

    func testChoosingAnAppWithAHiddenScratchpadYourselfIsLeftAlone() throws {
        let fixture = try makeFixture()
        let pad = addHiddenScratchpad(id: 981_501, to: fixture)

        try activate(pad, in: fixture)

        XCTAssertEqual(fixture.keyboard.taken, 0)
        XCTAssertEqual(fixture.manager.selectedManagedToken, pad)
    }

    func testAQuitNextToAnotherWindowLeavesTheKeyboardAlone() throws {
        let fixture = try makeFixture()
        let last = addWindow(id: 981_601, mode: .tiling, to: fixture)
        addWindow(id: 981_602, mode: .tiling, to: fixture)
        let pad = addHiddenScratchpad(id: 981_603, to: fixture)
        focus(last, in: fixture)

        fixture.controller.axEventHandler.handleAppTerminated(pid: last.pid)
        try activate(pad, in: fixture)

        XCTAssertEqual(fixture.keyboard.taken, 0)
    }

    private final class Keyboard {
        var taken = 0
    }

    private struct Fixture {
        let controller: WMController
        let monitor: Monitor
        let workspace: WorkspaceDescriptor.ID
        let keyboard: Keyboard
        @MainActor var manager: WorkspaceManager {
            controller.workspaceManager
        }
    }

    private func makeFixture() throws -> Fixture {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniWMHiddenScratchpadFocusTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let keyboard = Keyboard()
        let controller = WMController(
            settings: SettingsStore(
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
            ),
            windowFocusOperations: WindowFocusOperations(
                activateApp: { _ in },
                takeKeyboard: { keyboard.taken += 1 },
                focusSpecificWindow: { _, _, _ in },
                raiseWindow: { _ in }
            )
        )
        let monitor = Monitor(
            id: .init(displayId: 981_901),
            displayId: 981_901,
            frame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
            visibleFrame: CGRect(x: 0, y: 0, width: 2560, height: 1410),
            hasNotch: false,
            name: "HiddenScratchpadFocus"
        )
        controller.workspaceManager.applyMonitorConfigurationChange([monitor])
        let workspace = try XCTUnwrap(controller.workspaceManager.workspaceId(for: "1", createIfMissing: true))
        _ = controller.workspaceManager.focusWorkspace(named: "1")
        controller.axEventHandler.frontmostApplicationPIDProvider = { nil }
        controller.layoutRefreshController.fastFrameProvider = { _, _ in
            CGRect(x: 120, y: 80, width: 900, height: 620)
        }
        controller.hasStartedServices = true
        return Fixture(controller: controller, monitor: monitor, workspace: workspace, keyboard: keyboard)
    }

    @discardableResult
    private func addWindow(id: Int, mode: TrackedWindowMode, to fixture: Fixture) -> WindowToken {
        let pid = pid_t(id)
        let token = fixture.manager.addWindow(
            AXWindowRef(element: AXUIElementCreateApplication(pid), windowId: id),
            pid: pid,
            windowId: id,
            to: fixture.workspace,
            mode: mode
        )
        if mode == .floating {
            let frame = CGRect(x: 120, y: 80, width: 900, height: 620)
            fixture.manager.updateFloatingGeometry(frame: frame, for: token, referenceMonitor: fixture.monitor)
        }
        return token
    }

    private func addHiddenScratchpad(id: Int, to fixture: Fixture) -> WindowToken {
        let token = addWindow(id: id, mode: .floating, to: fixture)
        XCTAssertTrue(fixture.manager.setScratchpadMembership(token, to: 1))
        fixture.manager.setHiddenState(
            HiddenState(proportionalPosition: .zero, referenceMonitorId: fixture.monitor.id, reason: .scratchpad),
            for: token
        )
        return token
    }

    private func focus(_ token: WindowToken, in fixture: Fixture) {
        XCTAssertTrue(fixture.manager.setManagedFocus(token, in: fixture.workspace, onMonitor: fixture.monitor.id))
    }

    private func activate(_ token: WindowToken, in fixture: Fixture) throws {
        try fixture.controller.axEventHandler.handleManagedAppActivation(
            entry: XCTUnwrap(fixture.manager.entry(for: token)),
            isWorkspaceActive: true,
            appFullscreen: false,
            source: .workspaceDidActivateApplication
        )
    }
}
