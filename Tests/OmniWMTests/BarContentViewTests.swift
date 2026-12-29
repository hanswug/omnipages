// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import OmniWMAutomation
import XCTest

@MainActor
final class BarContentViewTests: XCTestCase {
    func testFitDecisionStepsThroughUntilFittingAndClampsAtMaximum() {
        let widths: [BarFitMode: CGFloat] = [
            .natural: 500,
            .tighter: 420,
            .compactScratchpads: 360,
            .cappedUnfocusedWorkspaces: 280,
            .collapsedUnfocusedWorkspaces: 220,
            .cappedFocusedWorkspace: 200,
            .barestFocusedWorkspace: 180
        ]

        XCTAssertEqual(
            BarFitDecision.choose(maximumWidth: 600) { widths[$0] ?? 0 },
            BarFitDecision(mode: .natural, preferredWidth: 500)
        )
        XCTAssertEqual(
            BarFitDecision.choose(maximumWidth: 370) { widths[$0] ?? 0 },
            BarFitDecision(mode: .compactScratchpads, preferredWidth: 360)
        )
        XCTAssertEqual(
            BarFitDecision.choose(maximumWidth: 150) { widths[$0] ?? 0 },
            BarFitDecision(mode: .barestFocusedWorkspace, preferredWidth: 150)
        )
    }

    func testPreferredWidthRespectsMaximumAndAllItemFramesStayInsideBounds() {
        let ws1 = UUID()
        let ws2 = UUID()
        let manyWindows = (1 ... 12).map { makeWindow(pid: 100, id: $0, appName: "App\($0)", focused: $0 == 1) }
        let otherWindows = (13 ... 24).map { makeWindow(pid: 200, id: $0, appName: "Other\($0)", focused: false) }
        let scratchWindows = (25 ... 28).map { makeWindow(pid: 300, id: $0, appName: "Note\($0)", focused: false) }

        let content = makeContent(
            items: [
                WorkspaceBarItem(
                    id: ws1,
                    name: "1",
                    rawName: "1",
                    isFocused: true,
                    tiledWindows: manyWindows,
                    floatingWindows: []
                ),
                WorkspaceBarItem(
                    id: ws2,
                    name: "2",
                    rawName: "2",
                    isFocused: false,
                    tiledWindows: otherWindows,
                    floatingWindows: []
                )
            ],
            scratchpads: [
                WorkspaceBarScratchpadItem(index: 1, label: "Notes", windows: scratchWindows, isVisible: false)
            ]
        )

        let view = BarContentView(frame: CGRect(x: 0, y: 0, width: 360, height: 32))
        view.maximumWidth = 360
        view.update(content)
        view.layoutSubtreeIfNeeded()

        XCTAssertLessThanOrEqual(view.preferredWidth, 360)
        // Nothing is cut off at the end: every item keeps the width it asked for.
        XCTAssertFalse(view.subviews.contains(where: \.isHidden))
        XCTAssertLessThan(view.preferredWidth, 360)
        for subview in view.subviews where !subview.isHidden {
            XCTAssertTrue(
                view.bounds.contains(subview.frame),
                "Subview \(subview.frame) outside bounds \(view.bounds)"
            )
        }
    }

    func testClickOnIconPerformsFocusWindowAndRightClickRequestsWindowMenu() throws {
        let wsId = UUID()
        let tiled = makeWindow(pid: 42, id: 1, appName: "Safari", focused: true)
        let floating = makeWindow(pid: 42, id: 2, appName: "Calculator", focused: false)
        let content = makeContent(
            items: [
                WorkspaceBarItem(
                    id: wsId,
                    name: "1",
                    rawName: "1",
                    isFocused: true,
                    tiledWindows: [tiled],
                    floatingWindows: [floating]
                )
            ],
            scratchpads: []
        )

        let delegate = RecordingDelegate()
        let view = BarContentView(frame: CGRect(x: 0, y: 0, width: 500, height: 32))
        view.delegate = delegate
        view.maximumWidth = 500
        view.update(content)
        view.layoutSubtreeIfNeeded()

        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 500, height: 32),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = view

        let dropInfo = view.dropWorkspaces()
        XCTAssertEqual(dropInfo.count, 1)
        XCTAssertEqual(dropInfo[0].id, wsId)
        XCTAssertEqual(dropInfo[0].icons.map(\.token), [tiled.id])

        let iconFrame = try XCTUnwrap(dropInfo[0].icons.first?.frame)
        let iconCenter = CGPoint(x: iconFrame.midX, y: iconFrame.midY)
        let hitView = try XCTUnwrap(view.hitTest(iconCenter))

        let down = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: iconCenter,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1
        ))
        let up = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseUp,
            location: iconCenter,
            modifierFlags: [],
            timestamp: 0.01,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 2,
            clickCount: 1,
            pressure: 0
        ))
        hitView.mouseDown(with: down)
        hitView.mouseUp(with: up)

        XCTAssertEqual(delegate.commands, [.focusWindow(tiled.id)])

        let rightDown = try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown,
            location: iconCenter,
            modifierFlags: [],
            timestamp: 0.02,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 3,
            clickCount: 1,
            pressure: 1
        ))
        hitView.rightMouseDown(with: rightDown)

        XCTAssertEqual(delegate.menus, [.window(wsId, tiled.id)])
    }

    func testBrandMarkConformsToStatusMenuButtonProvidingAndOpensMarkMenu() throws {
        let delegate = RecordingDelegate()
        let view = BarContentView(frame: CGRect(x: 0, y: 0, width: 300, height: 32))
        view.delegate = delegate
        view.update(makeContent(items: [], scratchpads: []))
        view.layoutSubtreeIfNeeded()

        let mark = try XCTUnwrap(view.subviews.first { $0 is any StatusMenuButtonProviding })
        XCTAssertEqual(mark.accessibilityRole(), .button)
        XCTAssertTrue(mark.accessibilityPerformPress())
        XCTAssertEqual(delegate.menus, [.mark])
    }

    private func makeWindow(pid: pid_t, id: Int, appName: String, focused: Bool) -> WorkspaceBarWindowItem {
        let token = WindowToken(pid: pid, windowId: id)
        return WorkspaceBarWindowItem(
            id: token,
            handle: WindowHandle(id: token),
            windowId: id,
            appName: appName,
            bundleId: nil,
            icon: nil,
            isFocused: focused,
            windowCount: 1,
            hiddenWindowCount: 0,
            allWindows: [
                WorkspaceBarWindowInfo(
                    id: token,
                    handle: WindowHandle(id: token),
                    windowId: id,
                    title: appName,
                    isFocused: focused,
                    isAppHidden: false
                )
            ]
        )
    }

    private func makeContent(
        items: [WorkspaceBarItem],
        scratchpads: [WorkspaceBarScratchpadItem]
    ) -> BarContent {
        BarContent(
            snapshot: WorkspaceBarSnapshot(
                projection: WorkspaceBarProjection(items: items, scratchpads: scratchpads),
                showLabels: true,
                backgroundOpacity: 0.9,
                barHeight: 32
            ),
            status: BarStatus(
                layout: .niri,
                padding: "Default",
                paddings: ["Default"],
                newWindows: .standard,
                visibleContainers: 2
            ),
            map: .columns(.init(pages: [0 ..< 2], focused: 0, visibleCount: 2, landing: .newColumn(at: 2))),
            appMenu: nil,
            textColor: nil,
            accentColor: nil
        )
    }
}

@MainActor
private final class RecordingDelegate: BarContentViewDelegate {
    var commands: [BarCommand] = []
    var menus: [BarMenuTarget] = []
    var drags: [BarDragPhase] = []

    func barView(_: NSView, perform command: BarCommand, from _: NSView) {
        commands.append(command)
    }

    func barView(_: NSView, showMenuFor target: BarMenuTarget, from _: NSView) {
        menus.append(target)
    }

    func barView(_: NSView, drag phase: BarDragPhase, at _: CGPoint) {
        drags.append(phase)
    }
}
