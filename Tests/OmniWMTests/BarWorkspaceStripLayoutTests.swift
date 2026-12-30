// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import CoreGraphics
@testable import OmniWM
import OmniWMAutomation
import OmniWMIPC
import XCTest

@MainActor
final class BarWorkspaceStripLayoutTests: XCTestCase {
    func testPageLinesAtRightPlacesForVC1_2_3_5() {
        let metrics = BarMetrics(barHeight: 32, fitMode: .natural)
        let expectations: [(vc: Int, expectedGaps: [Int])] = [
            (1, [0, 1, 2, 3, 4]),
            (2, [1, 3]),
            (3, [2]),
            (5, [4])
        ]

        for (vc, expectedGaps) in expectations {
            let (engine, workspace, geometry, tokens) = makeEngine(windowCount: 6, visibleCount: vc)
            let cut = engine.workspacePageCut(in: workspace, state: ViewportState(), geometry: geometry)
            let pageByColumnId = cut.pageByColumnId()
            let columns = engine.columns(in: workspace)
            let windows = tokens.enumerated().map { offset, token in
                windowItem(
                    token: token,
                    focused: offset == 0,
                    column: WorkspaceBarColumnMembership(
                        index: offset + 1,
                        isActiveTab: false,
                        page: pageByColumnId[columns[offset].id]
                    )
                )
            }
            let item = WorkspaceBarItem(
                id: workspace, name: "1", rawName: "1", isFocused: true,
                tiledWindows: windows, floatingWindows: []
            )
            let layout = BarWorkspaceItemView.computeLayout(item: item, showLabels: true, metrics: metrics)

            XCTAssertEqual(layout.pageSeparatorXs.count, expectedGaps.count, "VC\(vc)")
            for (sepIndex, slotIndex) in expectedGaps.enumerated() {
                let left = layout.tiledSlots[slotIndex].rect
                let right = layout.tiledSlots[slotIndex + 1].rect
                let sepX = layout.pageSeparatorXs[sepIndex]
                XCTAssertEqual(sepX, left.maxX + 3.5, accuracy: 0.01, "VC\(vc) sep \(sepIndex)")
                XCTAssertEqual(right.minX, sepX + 1.5 + 3.5, accuracy: 0.01, "VC\(vc) slot after sep \(sepIndex)")
            }
            if let firstSlot = layout.tiledSlots.first, let lastSlot = layout.tiledSlots.last {
                for sepX in layout.pageSeparatorXs {
                    XCTAssertGreaterThan(sepX, firstSlot.rect.maxX, "VC\(vc)")
                    XCTAssertLessThan(sepX, lastSlot.rect.minX, "VC\(vc)")
                }
            }
        }
    }

    func testTabsAndStackInSameColumnStandCloserWithoutPageLine() {
        let metrics = BarMetrics(barHeight: 32, fitMode: .natural)
        let windows = [
            windowItem(id: 1, focused: true, column: .init(index: 1, isActiveTab: true, page: 0)),
            windowItem(id: 2, column: .init(index: 1, isActiveTab: false, page: 0)),
            windowItem(id: 3, column: .init(index: 2, isActiveTab: false, page: 0)),
            windowItem(id: 4, column: .init(index: 3, isActiveTab: false, page: 1))
        ]
        let item = WorkspaceBarItem(
            id: UUID(), name: "1", rawName: "1", isFocused: true,
            tiledWindows: windows, floatingWindows: []
        )
        let layout = BarWorkspaceItemView.computeLayout(item: item, showLabels: true, metrics: metrics)

        XCTAssertEqual(layout.tiledSlots.count, 4)
        let sameColumnGap = layout.tiledSlots[1].rect.minX - layout.tiledSlots[0].rect.maxX
        let samePageGap = layout.tiledSlots[2].rect.minX - layout.tiledSlots[1].rect.maxX
        let pageBreakGap = layout.tiledSlots[3].rect.minX - layout.tiledSlots[2].rect.maxX

        XCTAssertEqual(sameColumnGap, 1, accuracy: 0.01)
        XCTAssertLessThan(sameColumnGap, metrics.innerSpacing)
        XCTAssertEqual(samePageGap, metrics.innerSpacing, accuracy: 0.01)
        XCTAssertEqual(pageBreakGap, 8.5, accuracy: 0.01)
        XCTAssertEqual(layout.pageSeparatorXs.count, 1)
        XCTAssertEqual(layout.pageSeparatorXs[0], layout.tiledSlots[2].rect.maxX + 3.5, accuracy: 0.01)
    }

    func testNoPageLinesWithOneIconPerAppTreeLayoutOrFloating() {
        let metrics = BarMetrics(barHeight: 32, fitMode: .natural)

        // One icon per app / Dwindle: column is nil.
        let noColumns = WorkspaceBarItem(
            id: UUID(), name: "1", rawName: "1", isFocused: true,
            tiledWindows: [
                windowItem(id: 1, focused: true, count: 2, column: nil),
                windowItem(id: 2, count: 1, column: nil),
                windowItem(id: 3, count: 3, column: nil)
            ],
            floatingWindows: []
        )
        let noColumnsLayout = BarWorkspaceItemView.computeLayout(item: noColumns, showLabels: true, metrics: metrics)
        XCTAssertTrue(noColumnsLayout.pageSeparatorXs.isEmpty)

        // Floating icons never get page lines around or between them.
        let withFloating = WorkspaceBarItem(
            id: UUID(), name: "1", rawName: "1", isFocused: true,
            tiledWindows: [
                windowItem(id: 1, focused: true, column: .init(index: 1, isActiveTab: false, page: 0)),
                windowItem(id: 2, column: .init(index: 2, isActiveTab: false, page: 1))
            ],
            floatingWindows: [
                windowItem(id: 10, column: nil),
                windowItem(id: 11, column: nil)
            ]
        )
        let floatingLayout = BarWorkspaceItemView.computeLayout(item: withFloating, showLabels: true, metrics: metrics)
        XCTAssertEqual(floatingLayout.pageSeparatorXs.count, 1)
        XCTAssertLessThan(floatingLayout.pageSeparatorXs[0], floatingLayout.tiledSlots[1].rect.minX)
        let floatingGap = floatingLayout.floatingSlots[1].rect.minX - floatingLayout.floatingSlots[0].rect.maxX
        XCTAssertEqual(floatingGap, metrics.innerSpacing, accuracy: 0.01)
    }

    func testCappedIconsOnlyDrawLinesBetweenShownIcons() {
        let windows = [
            windowItem(id: 1, column: .init(index: 1, isActiveTab: false, page: 0)),
            windowItem(id: 2, column: .init(index: 2, isActiveTab: false, page: 0)),
            windowItem(id: 3, focused: true, column: .init(index: 3, isActiveTab: false, page: 1)),
            windowItem(id: 4, column: .init(index: 4, isActiveTab: false, page: 1)),
            windowItem(id: 5, column: .init(index: 5, isActiveTab: false, page: 2)),
            windowItem(id: 6, column: .init(index: 6, isActiveTab: false, page: 2))
        ]
        let focusedItem = WorkspaceBarItem(
            id: UUID(), name: "1", rawName: "1", isFocused: true,
            tiledWindows: windows, floatingWindows: []
        )
        // Cap 2 around index 2 shows indices [1, 2] -> pages [0, 1] -> 1 line between them.
        let barest = BarWorkspaceItemView.computeLayout(
            item: focusedItem,
            showLabels: true,
            metrics: BarMetrics(barHeight: 32, fitMode: .barestFocusedWorkspace)
        )
        XCTAssertEqual(barest.tiledSlots.count, 2)
        XCTAssertEqual(barest.pageSeparatorXs.count, 1)
        XCTAssertGreaterThan(barest.pageSeparatorXs[0], barest.tiledSlots[0].rect.maxX)
        XCTAssertLessThan(barest.pageSeparatorXs[0], barest.tiledSlots[1].rect.minX)

        // Unfocused cap 3 shows indices [0, 1, 2] -> pages [0, 0, 1] -> 1 line between slots 1 and 2.
        let unfocusedItem = WorkspaceBarItem(
            id: UUID(), name: "2", rawName: "2", isFocused: false,
            tiledWindows: windows.map { w in
                windowItem(token: w.id, focused: false, column: w.column)
            },
            floatingWindows: []
        )
        let cappedUnfocused = BarWorkspaceItemView.computeLayout(
            item: unfocusedItem,
            showLabels: true,
            metrics: BarMetrics(barHeight: 32, fitMode: .cappedUnfocusedWorkspaces)
        )
        XCTAssertEqual(cappedUnfocused.tiledSlots.count, 3)
        XCTAssertEqual(cappedUnfocused.pageSeparatorXs.count, 1)
        XCTAssertGreaterThan(cappedUnfocused.pageSeparatorXs[0], cappedUnfocused.tiledSlots[1].rect.maxX)
        XCTAssertLessThan(cappedUnfocused.pageSeparatorXs[0], cappedUnfocused.tiledSlots[2].rect.minX)
    }

    func testModelChangesWhenOnlyVisibleContainersChanges() {
        let (engine, workspace, geometry, tokens) = makeEngine(windowCount: 4, visibleCount: 2)
        let columns = engine.columns(in: workspace)

        func snapshot() -> WorkspaceBarItem {
            let cut = engine.workspacePageCut(in: workspace, state: ViewportState(), geometry: geometry)
            let pages = cut.pageByColumnId()
            let windows = tokens.enumerated().map { offset, token in
                windowItem(
                    token: token,
                    focused: offset == 0,
                    column: WorkspaceBarColumnMembership(
                        index: offset + 1,
                        isActiveTab: false,
                        page: pages[columns[offset].id]
                    )
                )
            }
            return WorkspaceBarItem(
                id: workspace, name: "1", rawName: "1", isFocused: true,
                tiledWindows: windows, floatingWindows: [],
                activePage: cut.activePage
            )
        }

        let before = snapshot()
        XCTAssertEqual(before.tiledWindows.map { $0.column?.page }, [0, 0, 1, 1])

        engine.visibleContainerCount = 3
        let after = snapshot()
        XCTAssertEqual(after.tiledWindows.map { $0.column?.page }, [0, 0, 0, 1])
        XCTAssertNotEqual(before, after)
    }

    func testJoinWhenFullTurnsTheNumberBlueAndBoldWithoutMovingTheBar() {
        let palette = BarPalette.make(textColor: nil, accentColor: nil)
        let light = BarPalette.make(textColor: SettingsColor(red: 0, green: 0, blue: 0, alpha: 1), accentColor: nil)
        for fitMode in [BarFitMode.natural, .cappedFocusedWorkspace] {
            let metrics = BarMetrics(barHeight: 32, fitMode: fitMode)
            let widths = [false, true].map { joins in
                let map = BarPageMap.columns(.init(
                    pages: [0 ..< 2], focused: 0, visibleCount: 2, landing: .newColumn(at: 1), joinsWhenFull: joins
                ))
                let view = BarPageMapView(map: map, metrics: metrics, palette: palette) { _ in }
                XCTAssertEqual(view.joinsWhenFull, joins)
                return view.frame.width
            }
            XCTAssertEqual(widths[0], widths[1])
        }
        XCTAssertEqual(BarPageMapView.vcColor(joinsWhenFull: true, palette: palette), BarPageMapShapes.landingColor)
        XCTAssertNotEqual(BarPageMapView.vcColor(joinsWhenFull: true, palette: light), BarPageMapShapes.landingColor)
        XCTAssertEqual(
            BarPageMapView.vcColor(joinsWhenFull: false, palette: palette), palette.text.withAlphaComponent(0.85)
        )
    }

    func testPageMapViewWidthIsSameForVC1ThroughVC5() {
        let metrics = BarMetrics(barHeight: 32, fitMode: .natural)
        let widths = (1 ... 5).map { vc in
            BarPageMapView.preferredWidth(
                for: .columns(.init(pages: [0 ..< 2], focused: 0, visibleCount: vc, landing: .newColumn(at: 1))),
                metrics: metrics
            )
        }
        XCTAssertEqual(Set(widths).count, 1)

        let treeWidth = BarPageMapView.preferredWidth(
            for: .tiles(.init(windowCount: 2, hasFocused: true, landing: .right)),
            metrics: metrics
        )
        XCTAssertLessThan(treeWidth, widths[0])
    }

    func testFocusOnFloatingWindowKeepsActivePageLitAndPageChangeAloneChangesModel() {
        let tiledPage0 = windowItem(id: 1, focused: false, column: .init(index: 1, isActiveTab: false, page: 0))
        let tiledPage1 = windowItem(id: 2, focused: false, column: .init(index: 2, isActiveTab: false, page: 1))
        let floatingFocused = windowItem(id: 3, focused: true, column: nil)

        let itemOnPage1 = WorkspaceBarItem(
            id: UUID(), name: "1", rawName: "1", isFocused: true,
            tiledWindows: [tiledPage0, tiledPage1],
            floatingWindows: [floatingFocused],
            activePage: 1
        )
        let darkPalette = BarPalette.make(textColor: nil, accentColor: nil)
        let lightPalette = BarPalette.make(
            textColor: SettingsColor(red: 0, green: 0, blue: 0, alpha: 1),
            accentColor: nil
        )
        let metrics = BarMetrics(barHeight: 32, fitMode: .natural)

        let darkView = makeWorkspaceView(item: itemOnPage1, metrics: metrics, palette: darkPalette)
        XCTAssertEqual(darkView.iconAlpha(for: tiledPage1), 0.75, accuracy: 0.001)
        XCTAssertEqual(darkView.iconAlpha(for: tiledPage0), 0.45, accuracy: 0.001)
        XCTAssertEqual(darkView.iconAlpha(for: floatingFocused), 1.0, accuracy: 0.001)

        let lightView = makeWorkspaceView(item: itemOnPage1, metrics: metrics, palette: lightPalette)
        XCTAssertEqual(lightView.iconAlpha(for: tiledPage1), 0.9, accuracy: 0.001)
        XCTAssertEqual(lightView.iconAlpha(for: tiledPage0), 0.65, accuracy: 0.001)

        var itemOnPage0 = itemOnPage1
        itemOnPage0.activePage = 0
        XCTAssertNotEqual(itemOnPage1, itemOnPage0)

        let (engine, workspace, geometry, _) = makeEngine(windowCount: 4, visibleCount: 2)
        var state = ViewportState()
        state.activeColumnIndex = 0
        let firstCut = engine.workspacePageCut(in: workspace, state: state, geometry: geometry)
        state.activeColumnIndex = 2
        let secondCut = engine.workspacePageCut(in: workspace, state: state, geometry: geometry)
        XCTAssertEqual(firstCut.activePage, 0)
        XCTAssertEqual(secondCut.activePage, 1)
    }

    func testPageDividerWidthAndFolderTabWidthsStayFixedInDevicePixels() {
        for sepX in [10.0, 10.25, 10.5, 10.75] as [CGFloat] {
            let rect1x = BarWorkspaceItemView.pageDividerRect(at: sepX, barHeight: 28, scale: 1, backingScale: 1)
            XCTAssertEqual(rect1x.width * 1, 2, accuracy: 0.001)
            XCTAssertEqual(rect1x.minX * 1, (rect1x.minX * 1).rounded(), accuracy: 0.001)

            let rect2x = BarWorkspaceItemView.pageDividerRect(at: sepX, barHeight: 28, scale: 1, backingScale: 2)
            XCTAssertEqual(rect2x.width * 2, 3, accuracy: 0.001)
            XCTAssertEqual(rect2x.minX * 2, (rect2x.minX * 2).rounded(), accuracy: 0.001)
        }

        let focusedFolder = BarPageMapShapes.make(.columns(.init(
            pages: [0 ..< 2], focused: 0, visibleCount: 2, landing: .joins(column: 0, .tabbed)
        ))).shapes
        let otherFolder = BarPageMapShapes.make(.columns(.init(
            pages: [0 ..< 3], focused: 0, visibleCount: 3, landing: .joins(column: 2, .tabbed)
        ))).shapes

        for backingScale in [1.0, 2.0] as [CGFloat] {
            for originX in [4.0, 4.5, 8.0] as [CGFloat] {
                let focusedRects = BarPageMapView.alignedShapeRects(
                    for: focusedFolder, originX: originX, originY: -2, scale: 1, backingScale: backingScale
                )
                XCTAssertEqual(focusedRects[0].width, focusedRects[1].width, accuracy: 0.001)
                XCTAssertEqual(focusedRects[0].minX, focusedRects[2].minX, accuracy: 0.001)
                XCTAssertEqual(focusedRects[1].maxX, focusedRects[2].maxX, accuracy: 0.001)

                let otherRects = BarPageMapView.alignedShapeRects(
                    for: otherFolder, originX: originX, originY: -2, scale: 1, backingScale: backingScale
                )
                XCTAssertEqual(otherRects[2].width, otherRects[3].width, accuracy: 0.001)
                XCTAssertEqual(otherRects[2].minX, otherRects[4].minX, accuracy: 0.001)
                XCTAssertEqual(otherRects[3].maxX, otherRects[4].maxX, accuracy: 0.001)
            }
        }
    }

    func testVCLabelShowsFullPrefixWhenWideAndDigitOnlyWhenTight() throws {
        let windows = (1 ... 12).map { index in
            windowItem(
                id: index,
                focused: index == 1,
                column: .init(index: index, isActiveTab: false, page: index / 3)
            )
        }
        let map = BarPageMap.columns(.init(
            pages: [0 ..< 3, 3 ..< 6], focused: 0, visibleCount: 3, landing: .newColumn(at: 1)
        ))
        let content = BarContent(
            snapshot: WorkspaceBarSnapshot(
                projection: WorkspaceBarProjection(
                    items: [
                        WorkspaceBarItem(
                            id: UUID(), name: "1", rawName: "1", isFocused: true,
                            tiledWindows: windows, floatingWindows: [], activePage: 0
                        )
                    ],
                    scratchpads: []
                ),
                showLabels: true,
                backgroundOpacity: 1,
                barHeight: 32
            ),
            status: BarStatus(
                layout: .niri, padding: "Wide 1", paddings: ["Wide 1"],
                newWindows: .standard, visibleContainers: 3
            ),
            map: map
        )

        let wideView = BarContentView(frame: CGRect(x: 0, y: 0, width: 900, height: 32))
        wideView.maximumWidth = 900
        wideView.update(content)
        let wideMapView = try XCTUnwrap(wideView.subviews.compactMap { $0 as? BarPageMapView }.first)
        XCTAssertEqual(wideMapView.vcLabel, "VC3")

        let tightView = BarContentView(frame: CGRect(x: 0, y: 0, width: 260, height: 32))
        tightView.maximumWidth = 260
        tightView.update(content)
        let tightMapView = try XCTUnwrap(tightView.subviews.compactMap { $0 as? BarPageMapView }.first)
        XCTAssertEqual(tightMapView.vcLabel, "3")
    }

    func testTabbedColumnKeepsIconOrderAndAssignsPagesToAllColumns() {
        let engine = NiriLayoutEngine()
        engine.visibleContainerCount = 2
        let workspace = WorkspaceDescriptor.ID()
        let area = CGRect(x: 0, y: 0, width: 1600, height: 900)
        let monitor = Monitor(
            id: .init(displayId: 531_032), displayId: 531_032, frame: area, visibleFrame: area,
            hasNotch: false, name: "Tabbed"
        )
        engine.moveWorkspace(workspace, to: monitor.id, monitor: monitor)
        let first = WindowToken(pid: 1, windowId: 1)
        let second = WindowToken(pid: 1, windowId: 2)
        let third = WindowToken(pid: 1, windowId: 3)
        let fourth = WindowToken(pid: 1, windowId: 4)
        _ = engine.syncWindows([first, second, third], in: workspace, selectedNodeId: nil)
        let selected = engine.columns(in: workspace)[0].windowNodes[0]
        engine.setNewWindowRule(NewWindowRule(place: .focused, join: .tabbed), for: workspace, on: monitor.id)
        let context = NiriInteractionContext(
            workspaceId: workspace, motion: .disabled, workingFrame: area, gaps: 10, orientation: .horizontal
        )
        _ = engine.syncWindows(
            [first, second, third, fourth], in: workspace, selectedNodeId: selected.id,
            join: NiriArrivalJoin(context: context) { _ in nil }
        )

        let columns = engine.columns(in: workspace)
        XCTAssertEqual(columns.count, 3)
        XCTAssertTrue(columns[0].isTabbed)
        let expectedOrder = columns.flatMap { $0.windowNodes.map(\.token) }

        let geometry = NiriSizingGeometry(workingFrame: area, gaps: 10, orientation: .horizontal)
        let cut = engine.workspacePageCut(in: workspace, state: ViewportState(), geometry: geometry)
        let pages = cut.pageByColumnId()
        XCTAssertEqual(pages[columns[0].id], 0)
        XCTAssertEqual(pages[columns[1].id], 0)
        XCTAssertEqual(pages[columns[2].id], 1)

        var windows: [WorkspaceBarWindowItem] = []
        for (offset, column) in columns.enumerated() {
            for node in column.windowNodes {
                windows.append(windowItem(
                    token: node.token,
                    focused: node.token == first,
                    column: .init(index: offset + 1, isActiveTab: false, page: pages[column.id])
                ))
            }
        }
        let item = WorkspaceBarItem(
            id: workspace, name: "1", rawName: "1", isFocused: true,
            tiledWindows: windows, floatingWindows: [], activePage: cut.activePage
        )
        let layout = BarWorkspaceItemView.computeLayout(
            item: item, showLabels: true, metrics: BarMetrics(barHeight: 32, fitMode: .natural)
        )
        XCTAssertEqual(layout.tiledSlots.map(\.window.id), expectedOrder)
        XCTAssertEqual(layout.pageSeparatorXs.count, 1)
    }

    func testWorkspaceDataChannelsIgnorePageOnlyBarChanges() {
        let area = CGRect(x: 0, y: 0, width: 1600, height: 900)
        let monitor = Monitor(
            id: .init(displayId: 531_033), displayId: 531_033, frame: area, visibleFrame: area,
            hasNotch: false, name: "Channels"
        )
        let workspaceId = WorkspaceDescriptor.ID()
        let first = windowItem(id: 1, focused: true, column: .init(index: 1, isActiveTab: false, page: 0))
        let second = windowItem(id: 2, focused: false, column: .init(index: 2, isActiveTab: false, page: 1))

        func scene(
            windows: [WorkspaceBarWindowItem],
            activePage: Int?,
            viewport: [NiriColumnViewportRelation] = [.intersecting, .after]
        ) -> DesiredSurfaceScene {
            let item = WorkspaceBarItem(
                id: workspaceId, name: "1", rawName: "1", isFocused: true,
                tiledWindows: windows, floatingWindows: [], activePage: activePage
            )
            let snapshot = WorkspaceBarSnapshot(
                projection: WorkspaceBarProjection(items: [item], scratchpads: [], layoutWindowTargets: false),
                showLabels: true, backgroundOpacity: 1, barHeight: 32
            )
            var result = DesiredSurfaceScene()
            result.bars = [DesiredBarSurface(monitor: monitor, visible: true, snapshot: snapshot)]
            result.niriColumns = [
                workspaceId: NiriColumnSummary(
                    columnIndexByToken: [first.id: 1, second.id: 2],
                    viewport: viewport
                )
            ]
            return result
        }

        let base = scene(windows: [first, second], activePage: 0)

        // Only activePage and column pages differ (e.g. VC changed or page turned): no bar channels.
        var secondSamePage = second
        secondSamePage.column = .init(index: 2, isActiveTab: false, page: 0)
        let pageOnlyDiff = scene(windows: [first, secondSamePage], activePage: 1)
        XCTAssertNotEqual(base.bars, pageOnlyDiff.bars)
        XCTAssertEqual(WMController.workspaceDataChannels(from: base, to: pageOnlyDiff), [])

        // Page turn with viewport change emits layoutChanged only.
        let pageTurn = scene(windows: [first, second], activePage: 1, viewport: [.before, .intersecting])
        XCTAssertEqual(WMController.workspaceDataChannels(from: base, to: pageTurn), [.layoutChanged])

        // Adding a new window still emits all workspace-bar channels.
        let third = windowItem(id: 3, focused: false, column: .init(index: 3, isActiveTab: false, page: 1))
        let withNewWindow = scene(windows: [first, second, third], activePage: 0)
        XCTAssertEqual(
            WMController.workspaceDataChannels(from: base, to: withNewWindow),
            [.workspaceBar, .windowsChanged, .layoutChanged]
        )
    }

    private func makeWorkspaceView(
        item: WorkspaceBarItem,
        metrics: BarMetrics,
        palette: BarPalette
    ) -> BarWorkspaceItemView {
        BarWorkspaceItemView(
            item: item,
            showLabels: true,
            metrics: metrics,
            palette: palette,
            onFocusWorkspace: { _ in },
            onWorkspaceMenu: { _ in },
            onFocusWindow: { _, _ in },
            onWindowList: { _, _ in },
            onWindowMenu: { _, _ in },
            onDrag: { _, _ in }
        )
    }

    private func makeEngine(
        windowCount: Int,
        visibleCount: Int
    ) -> (NiriLayoutEngine, WorkspaceDescriptor.ID, NiriSizingGeometry, [WindowToken]) {
        let engine = NiriLayoutEngine()
        engine.visibleContainerCount = visibleCount
        let workspace = WorkspaceDescriptor.ID()
        let area = CGRect(x: 0, y: 0, width: 1600, height: 900)
        let monitor = Monitor(
            id: .init(displayId: 531_031), displayId: 531_031, frame: area, visibleFrame: area,
            hasNotch: false, name: "Strip"
        )
        engine.moveWorkspace(workspace, to: monitor.id, monitor: monitor)
        let tokens = (1 ... windowCount).map { WindowToken(pid: 1, windowId: $0) }
        _ = engine.syncWindows(tokens, in: workspace, selectedNodeId: nil)
        let geometry = NiriSizingGeometry(workingFrame: area, gaps: 10, orientation: .horizontal)
        return (engine, workspace, geometry, tokens)
    }

    private func windowItem(
        id: Int,
        focused: Bool = false,
        count: Int = 1,
        column: WorkspaceBarColumnMembership?
    ) -> WorkspaceBarWindowItem {
        windowItem(token: WindowToken(pid: pid_t(id), windowId: id), focused: focused, count: count, column: column)
    }

    private func windowItem(
        token: WindowToken,
        focused: Bool = false,
        count: Int = 1,
        column: WorkspaceBarColumnMembership?
    ) -> WorkspaceBarWindowItem {
        WorkspaceBarWindowItem(
            id: token,
            handle: WindowHandle(id: token),
            windowId: token.windowId,
            appName: "App",
            bundleId: nil,
            icon: nil,
            isFocused: focused,
            windowCount: count,
            hiddenWindowCount: 0,
            allWindows: [],
            column: column
        )
    }
}
