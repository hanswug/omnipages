// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation
@testable import OmniWM
import XCTest

final class DwindleSingleWindowFitEngineTests: XCTestCase {
    private struct Fixture {
        let engine: DwindleLayoutEngine
        let workspaceId: WorkspaceDescriptor.ID
        let token: WindowToken
    }

    private func makeSingleWindowFixture() -> Fixture {
        let engine = DwindleLayoutEngine()
        let workspaceId = WorkspaceDescriptor.ID()
        let token = WindowToken(pid: 1, windowId: 1)
        _ = engine.addWindow(token: token, to: workspaceId, activeWindowFrame: nil)
        return Fixture(engine: engine, workspaceId: workspaceId, token: token)
    }

    func testFullScreenFillsTheScreen() {
        let fixture = makeSingleWindowFixture()
        let screen = CGRect(x: 0, y: 0, width: 2560, height: 1440)

        let frame = fixture.engine.calculateLayout(for: fixture.workspaceId, screen: screen)[fixture.token]

        XCTAssertEqual(frame, screen)
    }

    func testFillUsesBorderSafeFrameWhileFullscreenUsesFullscreenFrame() {
        let fixture = makeSingleWindowFixture()
        let workingFrame = CGRect(x: 24, y: 16, width: 1200, height: 760)
        let borderSafeFillFrame = CGRect(x: 8, y: 8, width: 1264, height: 784)
        let fullscreenFrame = CGRect(x: 0, y: 0, width: 1280, height: 800)

        let fillFrame = fixture.engine.calculateLayout(
            for: fixture.workspaceId,
            screen: workingFrame,
            borderSafeFillScreen: borderSafeFillFrame,
            fullscreenScreen: fullscreenFrame
        )[fixture.token]
        _ = fixture.engine.toggleFullscreen(in: fixture.workspaceId)
        let fullscreenResult = fixture.engine.calculateLayout(
            for: fixture.workspaceId,
            screen: workingFrame,
            borderSafeFillScreen: borderSafeFillFrame,
            fullscreenScreen: fullscreenFrame
        )[fixture.token]

        XCTAssertEqual(fillFrame, borderSafeFillFrame)
        XCTAssertEqual(fullscreenResult, fullscreenFrame)
    }

    func testFullscreenLeafInMultiWindowLayoutUsesFullscreenLayoutFrame() {
        let engine = DwindleLayoutEngine()
        let workspaceId = WorkspaceDescriptor.ID()
        let first = WindowToken(pid: 1, windowId: 1)
        let second = WindowToken(pid: 2, windowId: 2)
        _ = engine.addWindow(token: first, to: workspaceId, activeWindowFrame: nil)
        _ = engine.addWindow(token: second, to: workspaceId, activeWindowFrame: nil)
        _ = engine.toggleFullscreen(in: workspaceId)
        let workingFrame = CGRect(x: 24, y: 16, width: 1200, height: 760)
        let fullscreenFrame = CGRect(x: 0, y: 0, width: 1280, height: 800)

        let frames = engine.calculateLayout(
            for: workspaceId,
            screen: workingFrame,
            fullscreenScreen: fullscreenFrame
        )

        XCTAssertEqual(frames[second], fullscreenFrame)
        XCTAssertNotEqual(frames[first], fullscreenFrame)
    }
}

final class NiriSingleWindowFitEngineTests: XCTestCase {
    private struct Fixture {
        let engine: NiriLayoutEngine
        let workspaceId: WorkspaceDescriptor.ID
        let token: WindowToken
        let window: NiriWindow
    }

    private func makeSingleWindowFixture() -> Fixture {
        let engine = NiriLayoutEngine()
        let workspaceId = WorkspaceDescriptor.ID()
        let token = WindowToken(pid: 1, windowId: 1)
        let window = engine.addWindow(
            token: token,
            to: workspaceId,
            afterSelection: nil
        )
        return Fixture(engine: engine, workspaceId: workspaceId, token: token, window: window)
    }

    func testFillUsesBorderSafeFrame() {
        let fixture = makeSingleWindowFixture()
        let workingFrame = CGRect(x: 24, y: 16, width: 1200, height: 760)
        let borderSafeFillFrame = CGRect(x: 8, y: 8, width: 1264, height: 784)
        let fullscreenFrame = CGRect(x: 0, y: 0, width: 1280, height: 800)
        let area = WorkingAreaContext(
            workingFrame: workingFrame,
            borderSafeFillFrame: borderSafeFillFrame,
            fullscreenLayoutFrame: fullscreenFrame,
            viewFrame: fullscreenFrame,
            scale: 1
        )

        let frame = fixture.engine.calculateLayout(
            state: ViewportState(),
            workspaceId: fixture.workspaceId,
            monitorFrame: workingFrame,
            gaps: (horizontal: 12, vertical: 12),
            workingArea: area,
            orientation: .horizontal
        )[fixture.token]

        XCTAssertEqual(frame, borderSafeFillFrame)
        XCTAssertEqual(fixture.window.sizingMode, .normal)
    }

    func testFullscreenSizingUsesFullscreenLayoutFrame() {
        let fixture = makeSingleWindowFixture()
        fixture.window.sizingMode = .fullscreen
        let workingFrame = CGRect(x: 24, y: 16, width: 1200, height: 760)
        let fullscreenFrame = CGRect(x: 0, y: 0, width: 1280, height: 800)
        let area = WorkingAreaContext(
            workingFrame: workingFrame,
            fullscreenLayoutFrame: fullscreenFrame,
            viewFrame: fullscreenFrame,
            scale: 1
        )

        let frame = fixture.engine.calculateLayout(
            state: ViewportState(),
            workspaceId: fixture.workspaceId,
            monitorFrame: workingFrame,
            gaps: (horizontal: 12, vertical: 12),
            workingArea: area,
            orientation: .horizontal
        )[fixture.token]

        XCTAssertEqual(frame, fullscreenFrame)
    }

    func testMaximizedSizingUsesBorderSafeFrame() {
        let fixture = makeSingleWindowFixture()
        fixture.window.sizingMode = .maximized
        let workingFrame = CGRect(x: 24, y: 16, width: 1200, height: 760)
        let borderSafeFillFrame = CGRect(x: 8, y: 8, width: 1264, height: 784)
        let fullscreenFrame = CGRect(x: 0, y: 0, width: 1280, height: 800)
        let area = WorkingAreaContext(
            workingFrame: workingFrame,
            borderSafeFillFrame: borderSafeFillFrame,
            fullscreenLayoutFrame: fullscreenFrame,
            viewFrame: fullscreenFrame,
            scale: 1
        )

        let frame = fixture.engine.calculateLayout(
            state: ViewportState(),
            workspaceId: fixture.workspaceId,
            monitorFrame: workingFrame,
            gaps: (horizontal: 12, vertical: 12),
            workingArea: area,
            orientation: .horizontal
        )[fixture.token]

        XCTAssertEqual(frame, borderSafeFillFrame)
    }

    func testManualSingleWindowWidthStaysBoundedByWorkingFrame() throws {
        let fixture = makeSingleWindowFixture()
        let column = try XCTUnwrap(fixture.engine.columns(in: fixture.workspaceId).first)
        column.hasManualSingleWindowWidthOverride = true
        column.cachedWidth = 700
        let workingFrame = CGRect(x: 24, y: 16, width: 1200, height: 760)
        let fullscreenFrame = CGRect(x: 0, y: 0, width: 1280, height: 800)
        let area = WorkingAreaContext(
            workingFrame: workingFrame,
            fullscreenLayoutFrame: fullscreenFrame,
            viewFrame: fullscreenFrame,
            scale: 1
        )

        let frame = fixture.engine.calculateLayout(
            state: ViewportState(),
            workspaceId: fixture.workspaceId,
            monitorFrame: workingFrame,
            gaps: (horizontal: 12, vertical: 12),
            workingArea: area,
            orientation: .horizontal
        )[fixture.token]

        XCTAssertEqual(frame, CGRect(x: 274, y: 16, width: 700, height: 760))
    }

    func testHiddenPlacementKeepsOnePointReveal() {
        let monitor = HiddenPlacementMonitorContext(
            id: Monitor.ID(displayId: 1),
            frame: CGRect(x: 0, y: 0, width: 1280, height: 800),
            visibleFrame: CGRect(x: 0, y: 0, width: 1280, height: 760)
        )
        let size = CGSize(width: 400, height: 300)

        let placement = HiddenWindowPlacementResolver(
            monitor: monitor,
            monitors: [monitor]
        ).placement(
            for: size,
            requestedEdge: .maximum,
            orthogonalOrigin: 40,
            baseReveal: 1,
            orientation: .horizontal
        )
        let frame = placement.frame(for: size)

        XCTAssertEqual(frame.minX, monitor.visibleFrame.maxX - 1.0)
        XCTAssertEqual(frame.minY, 40)
        XCTAssertEqual(frame.width, size.width)
        XCTAssertEqual(frame.height, size.height)
    }
}

final class NiriSingleWindowMinimumSizeTests: XCTestCase {
    private let workingFrame = CGRect(x: 24, y: 16, width: 1200, height: 760)
    private let fullscreenFrame = CGRect(x: 0, y: 0, width: 1280, height: 800)

    private struct Fixture {
        let engine: NiriLayoutEngine
        let workspaceId: WorkspaceDescriptor.ID
        let token: WindowToken
        let column: NiriContainer
    }

    private func makeFixture(minWidth: CGFloat, minHeight: CGFloat) -> Fixture {
        let engine = NiriLayoutEngine()
        let workspaceId = WorkspaceDescriptor.ID()
        let token = WindowToken(pid: 1, windowId: 1)
        _ = engine.addWindow(token: token, to: workspaceId, afterSelection: nil)
        engine.updateWindowConstraints(
            for: token,
            constraints: WindowSizeConstraints(
                minSize: CGSize(width: minWidth, height: minHeight),
                maxSize: .zero,
                isFixed: false
            ),
            in: workspaceId,
            motion: .enabled
        )
        return Fixture(
            engine: engine,
            workspaceId: workspaceId,
            token: token,
            column: engine.columns(in: workspaceId)[0]
        )
    }

    private func layoutFrame(_ fixture: Fixture) -> CGRect? {
        let area = WorkingAreaContext(
            workingFrame: workingFrame,
            fullscreenLayoutFrame: fullscreenFrame,
            viewFrame: fullscreenFrame,
            scale: 1
        )
        return fixture.engine.calculateLayout(
            state: ViewportState(),
            workspaceId: fixture.workspaceId,
            monitorFrame: workingFrame,
            gaps: (horizontal: 12, vertical: 12),
            workingArea: area,
            orientation: .horizontal
        )[fixture.token]
    }

    func testFillFitExpandsToOversizedMin() throws {
        let fixture = makeFixture(minWidth: 1300, minHeight: 900)

        let frame = try XCTUnwrap(layoutFrame(fixture))

        XCTAssertEqual(frame.width, 1300)
        XCTAssertEqual(frame.height, 900)
    }

    func testManualWidthOverrideIsFlooredToMin() throws {
        let fixture = makeFixture(minWidth: 1000, minHeight: 1)
        fixture.column.hasManualSingleWindowWidthOverride = true
        fixture.column.cachedWidth = 300

        let frame = try XCTUnwrap(layoutFrame(fixture))

        XCTAssertEqual(frame.width, 1000)
    }
}
