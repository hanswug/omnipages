// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import ApplicationServices
import CoreGraphics
import Foundation
@testable import OmniWM
import XCTest

/// The eight sizing keys mean the same in columns and in Dwindle. A window's share is measured the same way
/// in both: of the screen in columns, of its split in Dwindle.
@MainActor
final class SizingKeysTests: XCTestCase {
    private enum Axis: CaseIterable {
        case width, height
    }

    private enum Layout: CaseIterable {
        case columns, dwindle
    }

    private static let next: [Axis: HotkeyCommand] = [
        .width: .sizing(.cycleWindowPrimarySpanForward), .height: .sizing(.cycleWindowSecondarySpanForward)
    ]
    private static let previous: [Axis: HotkeyCommand] = [
        .width: .sizing(.cycleWindowPrimarySpanBackward), .height: .sizing(.cycleWindowSecondarySpanBackward)
    ]
    private static let grow: [Axis: HotkeyCommand] = [
        .width: .dwindle(.resizeAlongAxis(.horizontal, true)), .height: .dwindle(.resizeAlongAxis(.vertical, true))
    ]
    private static let shrink: [Axis: HotkeyCommand] = [
        .width: .dwindle(.resizeAlongAxis(.horizontal, false)), .height: .dwindle(.resizeAlongAxis(.vertical, false))
    ]
    private static let allEight: [HotkeyCommand] = Axis.allCases.flatMap {
        [next[$0], previous[$0], grow[$0], shrink[$0]].compactMap(\.self)
    }

    private static let presets = [0.25, 1.0 / 3, 0.5, 2.0 / 3, 0.75]
    private let screen = CGRect(x: 0, y: 0, width: 1600, height: 1000)

    func testNextAndPreviousWalkTheSharedPresetsAndStartOver() throws {
        for layout in Layout.allCases {
            for axis in Axis.allCases {
                let fixture = try makeFixture(layout, axis: axis)
                let other: Axis = axis == .width ? .height : .width
                let otherShare = layout == .dwindle ? try fixture.share(other) : nil
                try assertShare(fixture, axis, 0.5)
                for expected in [2.0 / 3, 0.75, 0.25, 1.0 / 3, 0.5] {
                    try fixture.press(Self.next[axis])
                    try assertShare(fixture, axis, expected)
                    try assertPageWhole(fixture, axis)
                }
                for expected in [1.0 / 3, 0.25, 0.75, 2.0 / 3, 0.5] {
                    try fixture.press(Self.previous[axis])
                    try assertShare(fixture, axis, expected)
                }
                if let otherShare {
                    XCTAssertEqual(try fixture.share(other), otherShare, "\(layout) \(axis)")
                }
            }
        }
    }

    func testTheOtherFourStepFivePercentAlongTheirAxis() throws {
        for layout in Layout.allCases {
            for axis in Axis.allCases {
                let fixture = try makeFixture(layout, axis: axis)
                for (command, expected) in [
                    (Self.grow[axis], 0.55), (Self.grow[axis], 0.6), (Self.shrink[axis], 0.55),
                    (Self.shrink[axis], 0.5), (Self.shrink[axis], 0.45)
                ] {
                    try fixture.press(command)
                    try assertShare(fixture, axis, expected)
                    try assertPageWhole(fixture, axis)
                }
                fixture.controller.settings.sizing.stepPercent = 10
                try fixture.press(Self.grow[axis])
                try assertShare(fixture, axis, 0.55)
            }
        }
    }

    func testTheSharedPresetsFromSettingsReachBothLayouts() throws {
        for layout in Layout.allCases {
            for axis in Axis.allCases {
                let fixture = try makeFixture(layout, axis: axis)
                fixture.controller.settings.sizing.presets = [0.4, 0.6]
                fixture.controller.updateNiriConfig(sizePresets: [0.4, 0.6])
                try fixture.press(Self.next[axis])
                try assertShare(fixture, axis, 0.6)
                try fixture.press(Self.next[axis])
                try assertShare(fixture, axis, 0.4)
            }
        }
    }

    func testAWindowThatRefusesDoesNotHoldUpThePresets() throws {
        for layout in Layout.allCases {
            for axis in Axis.allCases {
                let fixture = try makeFixture(layout, axis: axis, minimumShare: 0.4)
                try fixture.press(Self.previous[axis])
                try assertShare(fixture, axis, 0.4)
                try fixture.press(Self.previous[axis])
                try assertShare(fixture, axis, 0.75)
                for expected in [0.4, 0.5, 2.0 / 3] {
                    try fixture.press(Self.next[axis])
                    try assertShare(fixture, axis, expected)
                }
            }
        }
    }

    func testNarrowerAndShorterStopAtTheMinimumAndTheNextGrowShows() throws {
        for layout in Layout.allCases {
            for axis in Axis.allCases {
                let fixture = try makeFixture(layout, axis: axis, minimumShare: 0.4)
                for _ in 0 ..< 5 {
                    try fixture.press(Self.shrink[axis], expecting: nil)
                }
                try assertShare(fixture, axis, 0.4)
                try fixture.press(Self.grow[axis])
                try assertShare(fixture, axis, 0.45)
            }
        }
    }

    func testUndoTakesBackOnePress() throws {
        for layout in Layout.allCases {
            for axis in Axis.allCases {
                for command in [Self.next[axis], Self.previous[axis], Self.grow[axis], Self.shrink[axis]] {
                    let fixture = try makeFixture(layout, axis: axis)
                    try fixture.press(command)
                    let afterOne = try fixture.share(axis)
                    try fixture.press(command)
                    XCTAssertNotEqual(try fixture.share(axis), afterOne, accuracy: 0.01)
                    try fixture.press(.sizing(.undo))
                    try assertShare(fixture, axis, afterOne)
                }
            }
        }
    }

    func testALoneDwindleWindowHasNothingToSize() throws {
        let fixture = try makeFixture(.dwindle, axis: .width, windows: 1)
        for command in Self.allEight {
            try fixture.press(command, expecting: .noChange)
        }
        XCTAssertEqual(try fixture.frame().size, screen.size)
    }

    func testALoneColumnFillsThePageSoOnlyItsHeightChanges() throws {
        let narrow = try makeFixture(.columns, axis: .width, windows: 1)
        for command in [Self.next, Self.previous, Self.grow, Self.shrink].compactMap({ $0[.width] }) {
            try narrow.press(command)
            try assertShare(narrow, .width, 1)
        }

        let fixture = try makeFixture(.columns, axis: .height, windows: 1)
        try fixture.press(Self.next[.height])
        let first = try fixture.share(.height)
        try fixture.press(Self.next[.height])
        XCTAssertNotEqual(try fixture.share(.height), first, accuracy: 0.01)
        try fixture.press(Self.previous[.height])
        try assertShare(fixture, .height, first)
        try fixture.press(Self.shrink[.height])
        try assertShare(fixture, .height, first - 0.05)
        try fixture.press(Self.grow[.height])
        try assertShare(fixture, .height, first)
    }

    func testDwindleWithoutASplitAlongThatAxisDoesNothing() throws {
        let fixture = try makeFixture(.dwindle, axis: .width, windows: 2)
        let before = try fixture.frame()
        for command in [Self.next[.height], Self.previous[.height], Self.grow[.height], Self.shrink[.height]] {
            try fixture.press(command, expecting: .noChange)
        }
        XCTAssertEqual(try fixture.frame(), before)
    }

    func testWithAFloatingWindowFocusedTheKeysStillSizeTheTileLastSelected() throws {
        for layout in Layout.allCases {
            for axis in Axis.allCases {
                let fixture = try makeFixture(layout, axis: axis)
                let floating = fixture.addFloatingWindow()
                try fixture.press(Self.grow[axis])
                try assertShare(fixture, axis, 0.55)
                try fixture.press(Self.next[axis])
                try assertShare(fixture, axis, 2.0 / 3)
                XCTAssertEqual(fixture.controller.workspaceManager.entry(for: floating)?.mode, .floating)
                XCTAssertNil(fixture.controller.niriEngine?.findNode(for: floating, in: fixture.workspaceId))
                XCTAssertNil(fixture.controller.dwindleEngine?.findNode(for: floating, in: fixture.workspaceId))
            }
        }
    }

    func testEachSharesBothLayoutsAndAnswersToItsNewAndOldName() throws {
        let names: [(String, String, String)] = [
            ("cycleWindowPrimarySpanForward", "Next Width", "Cycle Window Primary Span Forward"),
            ("cycleWindowPrimarySpanBackward", "Previous Width", "Cycle Window Primary Span Backward"),
            ("cycleWindowSecondarySpanForward", "Next Height", "Cycle Window Secondary Span Forward"),
            ("cycleWindowSecondarySpanBackward", "Previous Height", "Cycle Window Secondary Span Backward"),
            ("resizeGrow.horizontal", "Wider", "Grow Horizontally"),
            ("resizeShrink.horizontal", "Narrower", "Shrink Horizontally"),
            ("resizeGrow.vertical", "Taller", "Grow Vertically"),
            ("resizeShrink.vertical", "Shorter", "Shrink Vertically")
        ]
        let controller = WindowAdmissionTestSupport.controller(prefix: "SizingKeysNames")
        let items = CommandPaletteSearch.buildCommandItems(from: controller)
        for (id, title, oldName) in names {
            let spec = try XCTUnwrap(ActionCatalog.spec(for: id))
            XCTAssertEqual(spec.title, title)
            XCTAssertEqual(spec.layoutCompatibility, .shared, title)
            for query in [title, oldName] {
                XCTAssertEqual(CommandPaletteSearch.filterCommandItems(items, query: query).first?.id, id, query)
            }
        }
        XCTAssertEqual(Set(Self.allEight.compactMap { ActionCatalog.spec(for: $0)?.id }), Set(names.map(\.0)))
    }

    func testOnAnUprightScreenWidthIsStillTheWayTheColumnsRun() throws {
        let fixture = try makeFixture(.columns, axis: .width, portrait: true)
        let before = try fixture.frame()
        try fixture.press(Self.next[.width])
        let after = try fixture.frame()
        XCTAssertGreaterThan(after.height, before.height)
        XCTAssertEqual(after.width, before.width)
    }

    /// In columns the other window takes what's left, so the page stays whole.
    private func assertPageWhole(
        _ fixture: Fixture, _ axis: Axis, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        guard fixture.layout == .columns else { return }
        let (filled, whole) = try fixture.page(axis)
        XCTAssertEqual(filled, whole, accuracy: 2, "page \(axis)", file: file, line: line)
    }

    private func assertShare(
        _ fixture: Fixture, _ axis: Axis, _ expected: CGFloat, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        XCTAssertEqual(
            try fixture.share(axis), expected, accuracy: 0.003, "\(fixture.layout) \(axis)", file: file, line: line
        )
    }

    /// Two windows that split the screen along the asked axis, the focused one holding half. Dwindle gets a
    /// third window, so that the focused one has a split along both axes.
    private func makeFixture(
        _ layout: Layout,
        axis: Axis,
        windows: Int? = nil,
        minimumShare: CGFloat? = nil,
        portrait: Bool = false
    ) throws -> Fixture {
        let controller = WindowAdmissionTestSupport.controller(prefix: "SizingKeys")
        addTeardownBlock { @MainActor in controller.layoutRefreshController.resetState() }
        let settings = controller.settings
        settings.borders.focusFeedback = .off
        settings.workspaceBar.enabled = false
        settings.gaps.size = layout == .columns ? 8 : 0
        settings.niri.visibleContainerCount = 2
        let frame = portrait ? CGRect(x: 0, y: 0, width: screen.height, height: screen.width) : screen
        let monitor = Monitor(
            id: .init(displayId: 48_000), displayId: 48_000, frame: frame, visibleFrame: frame,
            hasNotch: false, name: "Sizing Keys"
        )
        if portrait {
            settings.monitors.updateOrientationSettings(
                MonitorOrientationSettings(
                    monitorName: monitor.name, monitorDisplayId: monitor.displayId, orientation: .vertical
                ),
                for: monitor
            )
        }
        settings.workspaces.configurations = [
            WorkspaceConfiguration(
                name: "1", monitorAssignment: .specificDisplay(OutputId(from: monitor)),
                layoutType: layout == .columns ? .niri : .dwindle
            )
        ]
        controller.motionPolicy.animationsEnabled = false
        controller.setGapSize(settings.gaps.size, publishChange: false)
        controller.workspaceManager.applyMonitorConfigurationChange([monitor])
        controller.workspaceManager.applySettings()
        controller.applyPersistedSettings(settings, startServices: false)
        controller.syncMonitorsToNiriEngine()
        let workspaceId = try XCTUnwrap(controller.workspaceManager.workspaceId(named: "1"))
        XCTAssertTrue(controller.workspaceManager.setActiveWorkspace(workspaceId, on: monitor.id))
        let fixture = Fixture(
            controller: controller, layout: layout, workspaceId: workspaceId, monitor: monitor
        )
        switch layout {
        case .columns:
            try fixture.fillColumns(windows ?? 2, stacked: axis == .height, minimumShare: minimumShare)
        case .dwindle:
            try fixture.fillDwindle(windows ?? 3, axis: axis, minimumShare: minimumShare)
        }
        return fixture
    }

    @MainActor
    private final class Fixture {
        let controller: WMController
        let layout: Layout
        let workspaceId: WorkspaceDescriptor.ID
        let monitor: Monitor
        private let columns: PageFillFixture
        private var focused: WindowToken?

        init(controller: WMController, layout: Layout, workspaceId: WorkspaceDescriptor.ID, monitor: Monitor) {
            self.controller = controller
            self.layout = layout
            self.workspaceId = workspaceId
            self.monitor = monitor
            columns = PageFillFixture(controller: controller, workspaceId: workspaceId, monitor: monitor)
        }

        func fillColumns(_ count: Int, stacked: Bool, minimumShare: CGFloat?) throws {
            for index in 0 ..< count {
                try columns.addWindow(id: 480 + index)
            }
            try columns.focusColumn(0)
            controller.niriLayoutHandler.balanceSizes()
            try columns.settle()
            focused = columns.tokens.first
            if stacked, count > 1 {
                try columns.focusColumn(1)
                XCTAssertEqual(
                    controller.commandHandler.performCommand(.windowMovement(.consumeOrExpelLeft)), .executed
                )
                try columns.settle()
                focused = columns.tokens[1]
                try select(columns.tokens[1])
            }
            if let minimumShare, let focused {
                let working = controller.shownNiriGeometry(on: monitor)
                let gap = working.innerGap
                let size = CGSize(
                    width: stacked ? 1 : (working.workingFrame.width - gap) * minimumShare - gap,
                    height: stacked ? (working.workingFrame.height - gap) * minimumShare - gap : 1
                )
                controller.workspaceManager.setCachedConstraints(
                    WindowSizeConstraints(minSize: size, maxSize: .zero, isFixed: false), for: focused
                )
                try columns.settle()
            }
        }

        private func select(_ token: WindowToken) throws {
            let engine = try XCTUnwrap(controller.niriEngine)
            let node = try XCTUnwrap(engine.findNode(for: token, in: workspaceId))
            _ = controller.workspaceManager.commitWorkspaceSelection(
                nodeId: node.id, focusedToken: token, in: workspaceId, onMonitor: monitor.id
            )
            try columns.settle()
        }

        func fillDwindle(_ count: Int, axis: Axis, minimumShare: CGFloat?) throws {
            let engine = try XCTUnwrap(controller.dwindleEngine)
            let tokens = (0 ..< count).map { WindowToken(pid: pid_t(481_000 + $0), windowId: 481_100 + $0) }
            for token in tokens {
                _ = WindowAdmissionTestSupport.track(token, in: workspaceId, controller: controller)
            }
            controller.workspaceManager.withEngineMutationScope {
                for (index, token) in tokens.enumerated() {
                    if index == 2 {
                        engine.setSelectedNode(engine.findNode(for: tokens[1], in: workspaceId), in: workspaceId)
                    }
                    _ = engine.addWindow(token: token, to: workspaceId, activeWindowFrame: nil)
                    _ = engine.calculateLayout(for: workspaceId, screen: monitor.visibleFrame)
                }
                engine.setSelectedNode(engine.findNode(for: tokens[count - 1], in: workspaceId), in: workspaceId)
            }
            controller.dwindleLayoutHandler.withDwindleContext { engine, workspaceId in
                _ = engine.calculateLayout(for: workspaceId, screen: monitor.visibleFrame)
            }
            focused = tokens[count - 1]
            _ = controller.workspaceManager.setManagedFocus(tokens[count - 1], in: workspaceId)
            if let minimumShare, let focused {
                let split = try split(along: axis, above: focused)
                let area = try XCTUnwrap(split.node.cachedFrame)
                let size = CGSize(
                    width: axis == .width ? area.width * minimumShare : 1,
                    height: axis == .height ? area.height * minimumShare : 1
                )
                controller.workspaceManager.withEngineMutationScope {
                    engine.updateWindowConstraints(
                        for: focused,
                        constraints: WindowSizeConstraints(minSize: size, maxSize: .zero, isFixed: false)
                    )
                    _ = engine.calculateLayout(for: workspaceId, screen: monitor.visibleFrame)
                }
            }
        }

        private func split(along axis: Axis, above token: WindowToken) throws -> (node: DwindleNode, isFirst: Bool) {
            let engine = try XCTUnwrap(controller.dwindleEngine)
            var child = try XCTUnwrap(engine.findNode(for: token, in: workspaceId))
            while let parent = child.parent {
                if parent.splitOrientation == (axis == .width ? .horizontal : .vertical) {
                    return (parent, child.isFirstChild(of: parent))
                }
                child = parent
            }
            throw XCTSkip("no split along \(axis)")
        }

        func press(
            _ command: HotkeyCommand?, expecting result: ExternalCommandResult? = .executed,
            file: StaticString = #filePath, line: UInt = #line
        ) throws {
            let actual = controller.commandHandler.performCommand(try XCTUnwrap(command))
            if let result {
                XCTAssertEqual(actual, result, "\(layout) \(String(describing: command))", file: file, line: line)
            }
            switch layout {
            case .columns:
                try columns.settle()
            case .dwindle:
                let engine = try XCTUnwrap(controller.dwindleEngine)
                controller.workspaceManager.withEngineMutationScope {
                    _ = engine.calculateLayout(for: workspaceId, screen: monitor.visibleFrame)
                }
            }
        }

        func frame() throws -> CGRect {
            let token = try XCTUnwrap(focused)
            switch layout {
            case .columns:
                return try XCTUnwrap(try columns.frames()[token])
            case .dwindle:
                let engine = try XCTUnwrap(controller.dwindleEngine)
                var frames: [WindowToken: CGRect] = [:]
                controller.workspaceManager.withEngineMutationScope {
                    frames = engine.calculateLayout(for: workspaceId, screen: monitor.visibleFrame)
                }
                return try XCTUnwrap(frames[token])
            }
        }

        func share(_ axis: Axis) throws -> CGFloat {
            let token = try XCTUnwrap(focused)
            switch layout {
            case .columns:
                let working = controller.shownNiriGeometry(on: monitor)
                let frame = try frame()
                return axis == .width
                    ? (frame.width + working.innerGap) / (working.workingFrame.width - working.innerGap)
                    : (frame.height + working.innerGap) / (working.workingFrame.height - working.innerGap)
            case .dwindle:
                let split = try split(along: axis, above: token)
                let ratio = try XCTUnwrap(split.node.splitRatio)
                return split.isFirst ? ratio / 2 : 1 - ratio / 2
            }
        }

        /// What the two windows and their gaps cover along the axis, and the screen they should cover.
        func page(_ axis: Axis) throws -> (filled: CGFloat, whole: CGFloat) {
            let geometry = controller.shownNiriGeometry(on: monitor)
            let frames = try columns.frames()
            let sizes = try columns.tokens.map { token in
                let frame = try XCTUnwrap(frames[token])
                return axis == .width ? frame.width : frame.height
            }
            return (
                sizes.reduce(0, +) + CGFloat(sizes.count + 1) * geometry.innerGap,
                axis == .width ? geometry.workingFrame.width : geometry.workingFrame.height
            )
        }

        func addFloatingWindow() -> WindowToken {
            let token = controller.workspaceManager.addWindow(
                AXWindowRef(element: AXUIElementCreateApplication(482_000), windowId: 482_100),
                pid: 482_000,
                windowId: 482_100,
                to: workspaceId,
                mode: .floating
            )
            _ = controller.workspaceManager.setManagedFocus(token, in: workspaceId)
            return token
        }
    }
}
