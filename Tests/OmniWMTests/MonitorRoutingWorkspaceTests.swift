// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class MonitorRoutingWorkspaceTests: XCTestCase {
    private func makeSettings() -> SettingsStore {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniWMRoutingTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock {
            if FileManager.default.fileExists(atPath: root.path) {
                try FileManager.default.removeItem(at: root)
            }
        }
        return SettingsStore(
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
    }

    private func makeMonitor(_ displayId: CGDirectDisplayID, _ name: String, _ frame: CGRect) -> Monitor {
        Monitor(
            id: .init(displayId: displayId),
            displayId: displayId,
            frame: frame,
            visibleFrame: frame,
            hasNotch: false,
            name: name
        )
    }

    func testMacOSModeMatchesGeometryNeighbors() {
        let manager = WorkspaceManager(settings: makeSettings())
        let left = makeMonitor(1, "L", CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let right = makeMonitor(2, "R", CGRect(x: 1920, y: 0, width: 1920, height: 1080))
        manager.applyMonitorConfigurationChange([left, right])

        XCTAssertEqual(manager.adjacentMonitor(from: left.id, direction: .right)?.id, right.id)
        XCTAssertEqual(manager.adjacentMonitor(from: right.id, direction: .left)?.id, left.id)
        XCTAssertNil(manager.adjacentMonitor(from: left.id, direction: .up))
    }

    func testMacOSModeIgnoresOffsetStackedMonitorsHorizontally() {
        let manager = WorkspaceManager(settings: makeSettings())
        let top = makeMonitor(1, "Top", CGRect(x: 100, y: 1080, width: 1920, height: 1080))
        let bottom = makeMonitor(2, "Bottom", CGRect(x: 0, y: 0, width: 1920, height: 1080))
        manager.applyMonitorConfigurationChange([top, bottom])

        XCTAssertNil(manager.adjacentMonitor(from: top.id, direction: .left))
        XCTAssertNil(manager.adjacentMonitor(from: bottom.id, direction: .right))
        XCTAssertEqual(manager.adjacentMonitor(from: top.id, direction: .down)?.id, bottom.id)
        XCTAssertEqual(manager.adjacentMonitor(from: bottom.id, direction: .up)?.id, top.id)
    }
}
