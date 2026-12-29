// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import OmniWMAutomation
import OmniWMIPC
import XCTest

// The page map shows where the next window lands. It has to be where it does land.
@MainActor
final class BarPageMapRuleTests: XCTestCase {
    func testTheLandingSpotIsWhereTheNextWindowGoes() throws {
        for place in IPCNewWindowPlace.allCases {
            for join in IPCNewWindowJoin.allCases {
                for joinsWhenFull in [false, true] {
                    for visible in [1, 3, 5] {
                        let rule = NewWindowRule(place: place, join: join, joinsWhenFull: joinsWhenFull)
                        try assertLanding(rule, visible: visible)
                    }
                }
            }
        }
    }

    private func assertLanding(_ rule: NewWindowRule, visible: Int) throws {
        let engine = NiriLayoutEngine()
        engine.visibleContainerCount = visible
        let workspace = WorkspaceDescriptor.ID()
        let area = CGRect(x: 0, y: 0, width: 1600, height: 900)
        let monitor = Monitor(
            id: .init(displayId: 531_030), displayId: 531_030, frame: area, visibleFrame: area,
            hasNotch: false, name: "Map"
        )
        engine.moveWorkspace(workspace, to: monitor.id, monitor: monitor)
        engine.setNewWindowRule(rule, for: workspace, on: monitor.id)
        let present = (1 ... 3).map { WindowToken(pid: 1, windowId: $0) }
        let incoming = WindowToken(pid: 1, windowId: 4)
        _ = engine.syncWindows(present, in: workspace, selectedNodeId: nil)
        let before = engine.columns(in: workspace).map { $0.windowNodes.map(\.token) }
        let selected = engine.columns(in: workspace)[1].windowNodes[0]

        let spot = engine.landingSpot(for: NiriInsertionTarget(
            workspaceId: workspace, selectedNodeId: selected.id, focusedToken: nil
        ))
        let context = NiriInteractionContext(
            workspaceId: workspace, motion: .disabled, workingFrame: area, gaps: 10, orientation: .horizontal
        )
        _ = engine.syncWindows(
            present + [incoming], in: workspace, selectedNodeId: selected.id,
            join: NiriArrivalJoin(context: context) { _ in nil }
        )

        let after = engine.columns(in: workspace).map { $0.windowNodes.map(\.token) }
        let label = "\(rule.place) \(rule.join) full \(rule.joinsWhenFull) vc \(visible)"
        switch spot {
        case let .newColumn(index):
            var expected = before
            expected.insert([incoming], at: index)
            XCTAssertEqual(after, expected, label)
        case let .joins(index, join):
            XCTAssertEqual(after.count, before.count, label)
            XCTAssertEqual(Set(after[index]), Set(before[index] + [incoming]), label)
            XCTAssertEqual(engine.columns(in: workspace)[index].isTabbed, join == .tabbed, label)
        }
    }
}
