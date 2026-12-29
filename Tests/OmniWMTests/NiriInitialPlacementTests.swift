// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import ApplicationServices
import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class NiriInitialPlacementTests: XCTestCase {
    private typealias Fixture = NiriInitialPlacementFixture

    func testCreateTimeAnchorSurvivesLaterFocusAcrossAdmissionRoutes() async throws {
        for route in Fixture.AdmissionRoute.allCases {
            let fixture = try Fixture()
            defer { fixture.stop() }
            let anchor = fixture.window()
            let nextFocus = fixture.window()
            let existing = [anchor, nextFocus]
            for window in existing { await fixture.admit(window) }
            _ = try fixture.plan()
            try fixture.focus(anchor)
            try fixture.use(.init(place: .focused, join: .tabbed))
            let incoming = fixture.window()
            switch route {
            case .create: fixture.beginCreate(incoming)
            case .focused,
                 .rescan: fixture.captureCreate(incoming)
            }
            try fixture.focus(nextFocus)
            switch route {
            case .create: await fixture.finishCreates()
            case .focused: fixture.finishViaFocus(incoming)
            case .rescan: fixture.finishViaRescan(incoming)
            }

            _ = try fixture.plan()
            try assertTab(incoming, after: anchor, in: fixture)
            try fixture.assertOwnColumn(nextFocus, displayMode: .normal)
        }
    }

    func testActivationBeforeCreationKeepsTheTabAnchorOnlyForTheOpeningApp() async throws {
        enum Activation: CaseIterable {
            case openingApp, duplicate, superseded, otherApp, invalidated, knownWindow, emptyReply
        }
        for activation in Activation.allCases {
            let fixture = try Fixture()
            defer { fixture.stop() }
            let neighbor = fixture.window()
            let anchor = fixture.window()
            for window in [neighbor, anchor] { await fixture.admit(window) }
            _ = try fixture.plan()
            try fixture.focus(anchor)
            try fixture.use(.init(place: .focused, join: .tabbed))

            let incoming = fixture.window()
            let activatingPID = activation == .otherApp ? fixture.window().token.pid : incoming.token.pid
            let controller = fixture.controller
            controller.hasStartedServices = true
            controller.eventIntake.open(sink: controller.eventInterpreter)
            defer { controller.eventIntake.close() }
            controller.factResolver.factProvider = { _ in nil }
            if activation == .duplicate || activation == .superseded {
                XCTAssertTrue(fixture.handler.handleAppActivation(
                    pid: activatingPID,
                    source: .workspaceDidActivateApplication
                ))
                if activation == .superseded {
                    XCTAssertTrue(fixture.handler.handleAppActivation(pid: fixture.window().token.pid))
                }
            }
            XCTAssertTrue(fixture.handler.handleAppActivation(pid: activatingPID))
            XCTAssertEqual(fixture.manager.nativeFocusOwner, .external(pid: activatingPID, windowId: nil))
            if activation == .invalidated {
                fixture.handler.invalidateActivationObservations()
            } else if activation == .knownWindow {
                _ = fixture.manager.recordExternalFocus(pid: activatingPID, windowId: incoming.token.windowId + 1)
            } else if activation == .emptyReply {
                controller.eventIntake.drainNow()
                XCTAssertEqual(fixture.manager.nativeFocusOwner, .external(pid: activatingPID, windowId: nil))
            }
            fixture.beginCreate(incoming, viaCGSEvent: true)
            let captured = try XCTUnwrap(fixture.handler.pendingCreatePlacementContext(for: incoming.token.windowId))
            XCTAssertNil(captured.focusedWorkspaceId)
            try fixture.focus(neighbor)
            await fixture.finishCreates()

            _ = try fixture.plan()
            let kept = activation == .openingApp || activation == .duplicate || activation == .emptyReply
            try assertTab(incoming, after: kept ? anchor : neighbor, in: fixture)
        }
    }

    func testEmptyActivationReplyKeepsTheTargetForOnlyTheFirstEligibleWindow() async throws {
        enum Arrival: CaseIterable {
            case direct, rescan, afterFloatingWindow, afterFocusChange
        }
        for arrival in Arrival.allCases {
            let fixture = try Fixture()
            defer { fixture.stop() }
            let neighbor = fixture.window()
            let anchor = fixture.window(pid: neighbor.token.pid)
            let existing = [neighbor, anchor]
            for window in existing { await fixture.admit(window) }
            _ = try fixture.plan()
            try fixture.focus(anchor)
            try fixture.use(.init(place: .focused, join: .tabbed))

            let incoming = fixture.window()
            let pid = incoming.token.pid
            let controller = fixture.controller
            controller.hasStartedServices = true
            controller.eventIntake.open(sink: controller.eventInterpreter)
            defer { controller.eventIntake.close() }
            controller.factResolver.factProvider = { _ in nil }
            XCTAssertTrue(fixture.handler.handleAppActivation(pid: pid))
            controller.eventIntake.drainNow()
            XCTAssertEqual(fixture.manager.nativeFocusOwner, .external(pid: pid, windowId: nil))

            if arrival == .afterFloatingWindow {
                let dialog = fixture.window(pid: pid, subrole: kAXDialogSubrole as String)
                await fixture.admit(dialog)
                XCTAssertEqual(fixture.manager.entry(for: dialog.token)?.mode, .floating)
            } else if arrival == .afterFocusChange {
                try fixture.focus(neighbor)
            }
            if arrival == .rescan {
                fixture.captureCreate(incoming)
                fixture.finishViaRescan(incoming)
            } else {
                await fixture.admit(incoming, viaCGSEvent: true)
            }
            _ = try fixture.plan()
            try assertTab(incoming, after: arrival == .afterFocusChange ? neighbor : anchor, in: fixture)
            XCTAssertEqual(fixture.engine.columns(in: fixture.source).count, existing.count)

            if arrival == .afterFocusChange { continue }
            XCTAssertEqual(fixture.manager.nativeFocusOwner, .external(pid: pid, windowId: nil))
            let later = fixture.window(pid: pid)
            fixture.beginCreate(later)
            let captured = try XCTUnwrap(fixture.handler.pendingCreatePlacementContext(for: later.token.windowId))
            XCTAssertNotEqual(captured.initialPlacementAnchor?.token, anchor.token)
        }
    }

    func testRailAndMinimumUseTheExistingFocusedColumnSizing() async throws {
        let fixture = try Fixture()
        defer { fixture.stop() }
        await fixture.admit(fixture.window())
        let anchor = fixture.window()
        await fixture.admit(anchor)
        let before = try fixture.plan()
        try fixture.focus(anchor)
        let original = try before.frame(for: anchor.token)
        let minimumWidth = original.width + fixture.controller.tabRailStyle.reservedWidth
        let bundleId = "org.omniwm.fixture.minimum-width"
        let incoming = fixture.window(bundleId: bundleId)
        fixture.controller.settings.appRules = [AppRule(bundleId: bundleId, minWidth: minimumWidth)]
        fixture.controller.updateAppRules()
        try fixture.use(.init(place: .focused, join: .tabbed))
        await fixture.admit(incoming)
        let after = try fixture.plan()

        try assertTab(incoming, after: anchor, in: fixture)
        let actual = try after.frame(for: incoming.token)
        XCTAssertGreaterThan(actual.width, original.width)
        XCTAssertGreaterThanOrEqual(actual.width, minimumWidth)
        XCTAssertFalse(after.startsNiriScroll)
    }

    private func assertTab(
        _ window: Fixture.Window, after anchor: Fixture.Window, in fixture: Fixture,
        workspace: WorkspaceDescriptor.ID? = nil,
        file: StaticString = #filePath, line: UInt = #line
    ) throws {
        let column = try fixture.column(window, in: workspace)
        XCTAssertTrue(column === (try fixture.column(anchor, in: workspace)), file: file, line: line)
        XCTAssertEqual(column.displayMode, .tabbed, file: file, line: line)
        XCTAssertEqual(column.windowNodes.map(\.token), [anchor.token, window.token], file: file, line: line)
        XCTAssertEqual(column.activeWindow?.token, window.token, file: file, line: line)
    }
}
